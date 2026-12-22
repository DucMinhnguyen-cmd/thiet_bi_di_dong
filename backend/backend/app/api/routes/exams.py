import html as html_lib
import os
import random
import re
import tempfile
from datetime import UTC, datetime, timedelta
from html.parser import HTMLParser

from fastapi import APIRouter, Depends, HTTPException, UploadFile
from pydantic import BaseModel
from sqlalchemy import text

from app.api.deps import CurrentUser, SessionDep, get_current_active_superuser
from app.models import User
from app.services.exam_parser import ExamParser

router = APIRouter(prefix="/exams", tags=["exams"])


class ExamUpdate(BaseModel):
    title: str | None = None
    description: str | None = None
    duration_minutes: int | None = None


class AnswerInput(BaseModel):
    question_id: int
    selected_label: str | None = None


class SubmitInput(BaseModel):
    answers: list[AnswerInput]


class QuestionUpdate(BaseModel):
    content: str | None = None
    correct_label: str | None = None
    hint: str | None = None
    shuffle_a: bool | None = None
    options: dict[str, str] | None = None


class PassageUpdate(BaseModel):
    title: str | None = None
    content_html: str | None = None


class ExamPartUpdate(BaseModel):
    direction: str | None = None
    shuffle_questions: bool | None = None
    shuffle_answers: bool | None = None


class QuestionGroupUpdate(BaseModel):
    title: str | None = None
    shuffle_questions: bool | None = None


def scalar(session: SessionDep, sql: str, params: dict) -> object:
    return session.exec(text(sql), params=params).one_or_none()


def sanitize_html(value: str) -> str:
    allowed = {"p", "br", "b", "strong", "table", "tr", "td", "th", "span", "img"}
    void = {"br", "img"}
    blocked_depth = 0

    class Cleaner(HTMLParser):
        def __init__(self):
            super().__init__(convert_charrefs=True)
            self.parts = []

        def handle_starttag(self, tag, attrs):
            nonlocal blocked_depth
            tag = tag.lower()
            if tag in ("script", "style", "iframe", "object", "embed"):
                blocked_depth += 1
                return
            if blocked_depth or tag not in allowed:
                return
            clean_attrs = []
            for name, value in attrs:
                name = name.lower()
                if tag == "span" and name == "class" and value == "blank":
                    clean_attrs.append((name, "blank"))
                elif tag == "span" and name == "data-q" and value and value.isdigit():
                    clean_attrs.append((name, value))
                elif tag == "img" and name == "src":
                    src = value or ""
                    if (
                        src.startswith("data:image/png;base64,")
                        or src.startswith("data:image/jpeg;base64,")
                        or src.startswith("data:image/gif;base64,")
                        or src.startswith("https://")
                        or src.startswith("http://")
                    ):
                        clean_attrs.append((name, src))
            attr_text = "".join(
                f' {name}="{html_lib.escape(attr_value, quote=True)}"'
                for name, attr_value in clean_attrs
            )
            self.parts.append(f"<{tag}{attr_text}>")
            if tag in void:
                self.parts[-1] = f"<{tag}{attr_text}>"

        def handle_endtag(self, tag):
            nonlocal blocked_depth
            tag = tag.lower()
            if tag in ("script", "style", "iframe", "object", "embed"):
                if blocked_depth:
                    blocked_depth -= 1
                return
            if blocked_depth or tag not in allowed or tag in void:
                return
            self.parts.append(f"</{tag}>")

        def handle_data(self, data):
            if not blocked_depth:
                self.parts.append(html_lib.escape(data, quote=False))

    cleaner = Cleaner()
    cleaner.feed(value or "")
    cleaner.close()
    return "".join(cleaner.parts)


@router.post("/upload")
def upload_exam(
    session: SessionDep,
    file: UploadFile,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    current_user = superuser
    if not file.filename or not file.filename.lower().endswith(".docx"):
        raise HTTPException(status_code=400, detail="Chỉ nhận file .docx")

    suffix = ".docx"
    fd, temp_path = tempfile.mkstemp(suffix=suffix)
    os.close(fd)
    parse_error = None
    try:
        with open(temp_path, "wb") as out:
            out.write(file.file.read())
        parser = ExamParser("2386400035")
        try:
            parsed = parser.parse(temp_path)
        except Exception as exc:
            parse_error = f"File DOCX không hợp lệ: {type(exc).__name__}: {exc}"
    finally:
        file.file.close()
        if os.path.exists(temp_path):
            os.unlink(temp_path)

    if parse_error:
        raise HTTPException(status_code=422, detail={"errors": [parse_error]})
    if parser.errors:
        raise HTTPException(status_code=422, detail={"errors": parser.errors})
    if not parsed.get("title") or not parsed.get("time"):
        raise HTTPException(
            status_code=422,
            detail={"errors": ["Thiếu tiêu đề đề thi hoặc thời gian hợp lệ."]},
        )

    try:
        result = session.exec(
            text("""
                INSERT INTO Exams (Title, Description, DurationMinutes, TagPrefix, SourceFileName, Status, CreatedBy)
                OUTPUT INSERTED.Id
                VALUES (:title, :description, :duration, :prefix, :source, 'draft', :created_by)
            """),
            params={
                "title": parsed["title"],
                "description": parsed["desc"],
                "duration": parsed["time"],
                "prefix": "2386400035",
                "source": file.filename,
                "created_by": current_user.id,
            },
        ).one()
        exam_id = int(result[0])

        for part in parsed["parts"]:
            part_result = session.exec(
                text("""
                    INSERT INTO ExamParts (ExamId, PartNumber, Direction, ShuffleQuestions, ShuffleAnswers)
                    OUTPUT INSERTED.Id
                    VALUES (:exam_id, :part_number, :direction, :shuffle_q, :shuffle_a)
                """),
                params={
                    "exam_id": exam_id,
                    "part_number": part["part"],
                    "direction": part["direction"],
                    "shuffle_q": 1 if part["shuffle_q"] else 0,
                    "shuffle_a": 1 if part["shuffle_a"] else 0,
                },
            ).one()
            part_id = int(part_result[0])

            if part["part"] != 5:
                for index, group in enumerate(part["groups"]):
                    group_result = session.exec(
                        text("""
                            INSERT INTO QuestionGroups (PartId, Title, ShuffleQuestions, OrderIndex)
                            OUTPUT INSERTED.Id
                            VALUES (:part_id, :title, :shuffle_q, :order_index)
                        """),
                        params={
                            "part_id": part_id,
                            "title": group["title"],
                            "shuffle_q": 1 if group["shuffle_q"] else 0,
                            "order_index": index,
                        },
                    ).one()
                    group_id = int(group_result[0])

                    for passage_index, passage in enumerate(group["passages"]):
                        session.exec(
                            text("""
                                INSERT INTO Passages (GroupId, Title, ContentHtml, OrderIndex)
                                VALUES (:group_id, :title, :content, :order_index)
                            """),
                            params={
                                "group_id": group_id,
                                "title": passage["title"],
                                "content": sanitize_html(passage["html"]),
                                "order_index": passage_index,
                            },
                        )

                    for question in group["questions"]:
                        insert_question(session, exam_id, part_id, group_id, question)
            else:
                for question in part["questions"]:
                    insert_question(session, exam_id, part_id, None, question)

        session.commit()
        return {"id": exam_id, "status": "draft", "title": parsed["title"]}
    except Exception:
        session.rollback()
        raise


def insert_question(
    session, exam_id: int, part_id: int, group_id: int | None, question: dict
) -> None:
    del exam_id
    result = session.exec(
        text("""
            INSERT INTO Questions
                (PartId, GroupId, QuestionNo, Content, CorrectLabel, Hint, ShuffleAnswers)
            OUTPUT INSERTED.Id
            VALUES (:part_id, :group_id, :question_no, :content, :key, :hint, :shuffle_a)
        """),
        params={
            "part_id": part_id,
            "group_id": group_id,
            "question_no": question["num"],
            "content": question["text"],
            "key": question["key"],
            "hint": question["hint"],
            "shuffle_a": None
            if question["shuffle_a"] is None
            else (1 if question["shuffle_a"] else 0),
        },
    ).one()
    question_id = int(result[0])
    for label in ("A", "B", "C", "D"):
        session.exec(
            text("""
                INSERT INTO Options (QuestionId, Label, Content)
                VALUES (:question_id, :label, :content)
            """),
            params={
                "question_id": question_id,
                "label": label,
                "content": question["options"][label],
            },
        )


@router.get("/")
def list_exams(
    session: SessionDep, superuser: User = Depends(get_current_active_superuser)
) -> list[dict]:
    del superuser
    rows = session.exec(
        text("""
        SELECT e.Id, e.Title, e.Description, e.DurationMinutes, e.Status,
               e.CreatedAt, e.PublishedAt,
               (SELECT COUNT(*) FROM Questions q
                JOIN ExamParts ep ON ep.Id=q.PartId WHERE ep.ExamId=e.Id) AS QuestionCount
        FROM Exams e ORDER BY e.CreatedAt DESC
    """)
    ).all()
    return [dict(r._mapping) for r in rows]


@router.get("/published")
def list_published_exams(session: SessionDep, current_user: CurrentUser) -> list[dict]:
    del current_user
    rows = session.exec(
        text("""
        SELECT e.Id, e.Title, e.Description, e.DurationMinutes,
               (SELECT COUNT(*) FROM Questions q
                JOIN ExamParts ep ON ep.Id=q.PartId WHERE ep.ExamId=e.Id) AS QuestionCount
        FROM Exams e WHERE e.Status='published' ORDER BY e.PublishedAt DESC
    """)
    ).all()
    return [dict(r._mapping) for r in rows]


@router.get("/{exam_id}")
def preview_exam(
    session: SessionDep,
    exam_id: int,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    exam = session.exec(
        text("""
        SELECT Id, Title, Description, DurationMinutes, Status, SourceFileName
        FROM Exams WHERE Id=:exam_id
    """),
        params={"exam_id": exam_id},
    ).one_or_none()
    if not exam:
        raise HTTPException(status_code=404, detail="Không tìm thấy đề thi")

    parts = session.exec(
        text("""
        SELECT Id, PartNumber, Direction, ShuffleQuestions, ShuffleAnswers
        FROM ExamParts WHERE ExamId=:exam_id ORDER BY PartNumber
    """),
        params={"exam_id": exam_id},
    ).all()

    result = {"exam": dict(exam._mapping), "parts": []}
    for part_row in parts:
        part = dict(part_row._mapping)
        part_id = part["Id"]
        groups = session.exec(
            text("""
            SELECT Id, Title, ShuffleQuestions, OrderIndex
            FROM QuestionGroups WHERE PartId=:part_id ORDER BY OrderIndex
        """),
            params={"part_id": part_id},
        ).all()
        part["groups"] = []
        for group_row in groups:
            group = dict(group_row._mapping)
            group_id = group["Id"]
            passages = session.exec(
                text("""
                SELECT Id, Title, ContentHtml, OrderIndex FROM Passages
                WHERE GroupId=:group_id ORDER BY OrderIndex
            """),
                params={"group_id": group_id},
            ).all()
            questions = session.exec(
                text("""
                SELECT Id, QuestionNo, Content, CorrectLabel, Hint, ShuffleAnswers
                FROM Questions WHERE GroupId=:group_id ORDER BY Id
            """),
                params={"group_id": group_id},
            ).all()
            group["passages"] = [dict(r._mapping) for r in passages]
            group["questions"] = [question_preview(session, r) for r in questions]
            part["groups"].append(group)

        questions = session.exec(
            text("""
            SELECT Id, QuestionNo, Content, CorrectLabel, Hint, ShuffleAnswers
            FROM Questions WHERE PartId=:part_id AND GroupId IS NULL ORDER BY Id
        """),
            params={"part_id": part_id},
        ).all()
        part["questions"] = [question_preview(session, r) for r in questions]
        result["parts"].append(part)
    return result


def question_preview(session: SessionDep, row) -> dict:
    question = dict(row._mapping)
    options = session.exec(
        text("""
        SELECT Label, Content FROM Options WHERE QuestionId=:question_id ORDER BY Label
    """),
        params={"question_id": question["Id"]},
    ).all()
    question["options"] = [dict(r._mapping) for r in options]
    return question


@router.patch("/{exam_id}")
def update_exam(
    exam_id: int,
    update: ExamUpdate,
    session: SessionDep,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    row = session.exec(
        text("SELECT Id, Status FROM Exams WHERE Id=:exam_id"),
        params={"exam_id": exam_id},
    ).one_or_none()
    if not row:
        raise HTTPException(status_code=404, detail="Không tìm thấy đề thi")
    if row.Status == "closed":
        raise HTTPException(status_code=409, detail="Đề đã đóng, không thể sửa")
    fields = update.model_dump(exclude_unset=True)
    if "title" in fields and (
        fields["title"] is None or not str(fields["title"]).strip()
    ):
        raise HTTPException(status_code=400, detail="Tiêu đề đề thi không được rỗng")
    if "duration_minutes" in fields and (
        fields["duration_minutes"] is None or fields["duration_minutes"] <= 0
    ):
        raise HTTPException(status_code=400, detail="Thời gian phải lớn hơn 0")
    mapping = {
        "title": "Title",
        "description": "Description",
        "duration_minutes": "DurationMinutes",
    }
    sets = [f"{mapping[key]}=:value_{key}" for key in fields]
    if sets:
        params = {"exam_id": exam_id}
        params.update({f"value_{key}": value for key, value in fields.items()})
        session.exec(
            text(f"UPDATE Exams SET {', '.join(sets)} WHERE Id=:exam_id"), params=params
        )
        session.commit()
    return {"id": exam_id, "updated": True}


@router.patch("/parts/{part_id}")
def update_exam_part(
    part_id: int,
    update: ExamPartUpdate,
    session: SessionDep,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    row = session.exec(
        text("""
        SELECT p.Id, e.Status
        FROM ExamParts p JOIN Exams e ON e.Id=p.ExamId
        WHERE p.Id=:part_id
    """),
        params={"part_id": part_id},
    ).one_or_none()
    if not row:
        raise HTTPException(status_code=404, detail="Không tìm thấy Part")
    if row.Status == "closed":
        raise HTTPException(status_code=409, detail="Đề đã đóng, không thể sửa")
    fields = update.model_dump(exclude_unset=True)
    mapping = {
        "direction": "Direction",
        "shuffle_questions": "ShuffleQuestions",
        "shuffle_answers": "ShuffleAnswers",
    }
    sets = []
    params = {"part_id": part_id}
    for key, value in fields.items():
        sets.append(f"{mapping[key]}=:value_{key}")
        if key in ("shuffle_questions", "shuffle_answers"):
            params[f"value_{key}"] = 1 if value else 0
        else:
            params[f"value_{key}"] = value
    if sets:
        session.exec(
            text(f"UPDATE ExamParts SET {', '.join(sets)} WHERE Id=:part_id"),
            params=params,
        )
        session.commit()
    return {"id": part_id, "updated": True}


@router.patch("/questions/{question_id}")
def update_question(
    question_id: int,
    update: QuestionUpdate,
    session: SessionDep,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    row = session.exec(
        text("""
        SELECT q.Id, e.Status
        FROM Questions q
        JOIN ExamParts p ON p.Id=q.PartId
        JOIN Exams e ON e.Id=p.ExamId
        WHERE q.Id=:question_id
    """),
        params={"question_id": question_id},
    ).one_or_none()
    if not row:
        raise HTTPException(status_code=404, detail="Không tìm thấy câu hỏi")
    if row.Status == "closed":
        raise HTTPException(status_code=409, detail="Đề đã đóng, không thể sửa")
    fields = update.model_dump(exclude_unset=True)
    if "correct_label" in fields:
        label = str(fields["correct_label"]).upper()
        if label not in ("A", "B", "C", "D"):
            raise HTTPException(
                status_code=400, detail="Đáp án đúng phải là A, B, C hoặc D"
            )
        fields["correct_label"] = label
    mapping = {
        "content": "Content",
        "correct_label": "CorrectLabel",
        "hint": "Hint",
        "shuffle_a": "ShuffleAnswers",
    }
    sets = [f"{mapping[key]}=:value_{key}" for key in fields if key in mapping]
    if sets:
        params = {"question_id": question_id}
        for key, value in fields.items():
            if key not in mapping:
                continue
            if key in ("content", "hint") and value is None:
                raise HTTPException(status_code=400, detail=f"{key} không được để null")
            if key == "shuffle_a":
                params[f"value_{key}"] = None if value is None else 1 if value else 0
            else:
                params[f"value_{key}"] = value
        session.exec(
            text(f"UPDATE Questions SET {', '.join(sets)} WHERE Id=:question_id"),
            params=params,
        )

    options = fields.get("options")
    if options is not None:
        for label in ("A", "B", "C", "D"):
            if label not in options:
                raise HTTPException(
                    status_code=400, detail="Thiếu đáp án A, B, C hoặc D"
                )
            content = str(options[label])
            if not content.strip():
                raise HTTPException(
                    status_code=400, detail=f"Đáp án {label} không được rỗng"
                )
            session.exec(
                text("""
                UPDATE Options SET Content=:content
                WHERE QuestionId=:question_id AND Label=:label
            """),
                params={"question_id": question_id, "label": label, "content": content},
            )
    session.commit()
    return {"id": question_id, "updated": True}


@router.patch("/passages/{passage_id}")
def update_passage(
    passage_id: int,
    update: PassageUpdate,
    session: SessionDep,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    row = session.exec(
        text("""
        SELECT p.Id, e.Status
        FROM Passages p
        JOIN QuestionGroups g ON g.Id=p.GroupId
        JOIN ExamParts ep ON ep.Id=g.PartId
        JOIN Exams e ON e.Id=ep.ExamId
        WHERE p.Id=:passage_id
    """),
        params={"passage_id": passage_id},
    ).one_or_none()
    if not row:
        raise HTTPException(status_code=404, detail="Không tìm thấy bài đọc")
    if row.Status == "closed":
        raise HTTPException(status_code=409, detail="Đề đã đóng, không thể sửa")
    fields = update.model_dump(exclude_unset=True)
    sets = []
    params = {"passage_id": passage_id}
    if "title" in fields:
        sets.append("Title=:title")
        params["title"] = fields["title"]
    if "content_html" in fields:
        sets.append("ContentHtml=:content_html")
        params["content_html"] = sanitize_html(fields["content_html"] or "")
    if sets:
        session.exec(
            text(f"UPDATE Passages SET {', '.join(sets)} WHERE Id=:passage_id"),
            params=params,
        )
        session.commit()
    return {"id": passage_id, "updated": True}


@router.patch("/groups/{group_id}")
def update_question_group(
    group_id: int,
    update: QuestionGroupUpdate,
    session: SessionDep,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    row = session.exec(
        text("""
        SELECT g.Id, e.Status
        FROM QuestionGroups g
        JOIN ExamParts ep ON ep.Id=g.PartId
        JOIN Exams e ON e.Id=ep.ExamId
        WHERE g.Id=:group_id
    """),
        params={"group_id": group_id},
    ).one_or_none()
    if not row:
        raise HTTPException(status_code=404, detail="Không tìm thấy nhóm câu hỏi")
    if row.Status == "closed":
        raise HTTPException(status_code=409, detail="Đề đã đóng, không thể sửa")
    fields = update.model_dump(exclude_unset=True)
    if "title" in fields and (fields["title"] is None or not fields["title"].strip()):
        raise HTTPException(status_code=400, detail="Tiêu đề nhóm không được rỗng")
    assignments = []
    params = {"group_id": group_id}
    for key, column in (("title", "Title"), ("shuffle_questions", "ShuffleQuestions")):
        if key not in fields:
            continue
        assignments.append(f"{column}=:{key}")
        value = fields[key]
        params[key] = int(value) if key == "shuffle_questions" else value
    if assignments:
        session.exec(
            text(
                f"UPDATE QuestionGroups SET {', '.join(assignments)} WHERE Id=:group_id"
            ),
            params=params,
        )
        session.commit()
    return {"id": group_id, "updated": True}


@router.post("/{exam_id}/publish")
def publish_exam(
    exam_id: int,
    session: SessionDep,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    row = session.exec(
        text("SELECT Id, Status FROM Exams WHERE Id=:exam_id"),
        params={"exam_id": exam_id},
    ).one_or_none()
    if not row:
        raise HTTPException(status_code=404, detail="Không tìm thấy đề thi")
    if row.Status == "closed":
        raise HTTPException(
            status_code=409, detail="Đề đã đóng, không thể xuất bản lại"
        )
    session.exec(
        text("""
        UPDATE Exams SET Status='published', PublishedAt=SYSUTCDATETIME()
        WHERE Id=:exam_id
    """),
        params={"exam_id": exam_id},
    )
    session.commit()
    return {"id": exam_id, "status": "published"}


@router.post("/{exam_id}/close")
def close_exam(
    exam_id: int,
    session: SessionDep,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    row = session.exec(
        text("SELECT Id FROM Exams WHERE Id=:exam_id"), params={"exam_id": exam_id}
    ).one_or_none()
    if not row:
        raise HTTPException(status_code=404, detail="Không tìm thấy đề thi")
    session.exec(
        text("UPDATE Exams SET Status='closed' WHERE Id=:exam_id"),
        params={"exam_id": exam_id},
    )
    session.commit()
    return {"id": exam_id, "status": "closed"}


@router.post("/{exam_id}/start")
def start_attempt(exam_id: int, session: SessionDep, current_user: CurrentUser) -> dict:
    exam = session.exec(
        text("""
        SELECT Id, Title, DurationMinutes, Status
        FROM Exams WHERE Id=:exam_id
    """),
        params={"exam_id": exam_id},
    ).one_or_none()
    if not exam:
        raise HTTPException(status_code=404, detail="Không tìm thấy đề thi")
    if exam.Status != "published":
        raise HTTPException(status_code=409, detail="Đề thi chưa được xuất bản")

    submit_expired_attempts(session, exam_id, current_user.id)
    now = datetime.now(UTC).replace(tzinfo=None)
    # Mở lại đề khi còn giờ thì làm tiếp lượt cũ, không reset đồng hồ.
    open_attempt = session.exec(
        text("""
        SELECT TOP 1 Id, StartedAt, DeadlineAt FROM Attempts
        WHERE ExamId=:exam_id AND UserId=:user_id
          AND SubmittedAt IS NULL AND DeadlineAt > :now
        ORDER BY Id DESC
    """),
        params={"exam_id": exam_id, "user_id": current_user.id, "now": now},
    ).one_or_none()
    stored: dict[int, tuple[int, str]] = {}
    saved_answers: list[dict] = []
    if open_attempt:
        attempt_id = int(open_attempt.Id)
        started = open_attempt.StartedAt
        deadline = open_attempt.DeadlineAt
        for row in session.exec(
            text("""
            SELECT QuestionId, DisplayNo, OptionOrder, SelectedLabel
            FROM AttemptAnswers WHERE AttemptId=:attempt_id ORDER BY DisplayNo
        """),
            params={"attempt_id": attempt_id},
        ).all():
            stored[row.QuestionId] = (row.DisplayNo, row.OptionOrder)
            if row.SelectedLabel is not None:
                saved_answers.append(
                    {
                        "question_id": row.QuestionId,
                        "selected_label": to_display_label(
                            row.SelectedLabel, row.OptionOrder
                        ),
                    }
                )
    else:
        started = now
        deadline = started + timedelta(minutes=int(exam.DurationMinutes))
        attempt_result = session.exec(
            text("""
            INSERT INTO Attempts (ExamId, UserId, StartedAt, DeadlineAt)
            OUTPUT INSERTED.Id
            VALUES (:exam_id, :user_id, :started, :deadline)
        """),
            params={
                "exam_id": exam_id,
                "user_id": current_user.id,
                "started": started,
                "deadline": deadline,
            },
        ).one()
        attempt_id = int(attempt_result[0])

    rng = random.Random(attempt_id)
    original_to_display: dict[int, int] = {}
    display_no = 101
    rendered_parts: list[dict] = []

    part_rows = session.exec(
        text("""
        SELECT Id, PartNumber, Direction, ShuffleQuestions, ShuffleAnswers
        FROM ExamParts WHERE ExamId=:exam_id ORDER BY PartNumber
    """),
        params={"exam_id": exam_id},
    ).all()

    for part_row in part_rows:
        part = dict(part_row._mapping)
        part_id = part["Id"]
        part["questions"] = []
        part["groups"] = []

        if part["PartNumber"] == 5:
            questions = session.exec(
                text("""
                SELECT Id, QuestionNo, Content, CorrectLabel, ShuffleAnswers
                FROM Questions WHERE PartId=:part_id AND GroupId IS NULL
                ORDER BY Id
            """),
                params={"part_id": part_id},
            ).all()
            question_rows = [dict(r._mapping) for r in questions]
            if stored:
                question_rows.sort(key=lambda q: stored[q["Id"]][0])
            elif part["ShuffleQuestions"]:
                rng.shuffle(question_rows)
            for question in question_rows:
                if stored:
                    display_no = stored[question["Id"]][0]
                original_to_display[question["QuestionNo"]] = display_no
                rendered = build_attempt_question(
                    session, question, part, rng, display_no, stored.get(question["Id"])
                )
                rendered["attempt_answer_id"] = None
                part["questions"].append(rendered)
                display_no += 1
        else:
            group_rows = session.exec(
                text("""
                SELECT Id, Title, ShuffleQuestions, OrderIndex
                FROM QuestionGroups WHERE PartId=:part_id ORDER BY OrderIndex
            """),
                params={"part_id": part_id},
            ).all()
            groups = [dict(r._mapping) for r in group_rows]
            if stored:
                first_display: dict[int, int] = {}
                for row in session.exec(
                    text("""
                    SELECT Id, GroupId FROM Questions
                    WHERE PartId=:part_id AND GroupId IS NOT NULL
                """),
                    params={"part_id": part_id},
                ).all():
                    number = stored[row.Id][0]
                    first_display[row.GroupId] = min(
                        number, first_display.get(row.GroupId, number)
                    )
                groups.sort(key=lambda g: first_display.get(g["Id"], 0))
            elif part["ShuffleQuestions"]:
                rng.shuffle(groups)

            for group in groups:
                group_id = group["Id"]
                question_rows = [
                    dict(r._mapping)
                    for r in session.exec(
                        text("""
                    SELECT Id, QuestionNo, Content, CorrectLabel, ShuffleAnswers
                    FROM Questions WHERE GroupId=:group_id ORDER BY Id
                """),
                        params={"group_id": group_id},
                    ).all()
                ]
                if stored:
                    question_rows.sort(key=lambda q: stored[q["Id"]][0])
                elif group["ShuffleQuestions"]:
                    rng.shuffle(question_rows)

                group_mapping: dict[int, int] = {}
                for question in question_rows:
                    if stored:
                        display_no = stored[question["Id"]][0]
                    original_to_display[question["QuestionNo"]] = display_no
                    group_mapping[question["QuestionNo"]] = display_no
                    display_no += 1

                passages = [
                    dict(r._mapping)
                    for r in session.exec(
                        text("""
                    SELECT Id, Title, ContentHtml, OrderIndex FROM Passages
                    WHERE GroupId=:group_id ORDER BY OrderIndex
                """),
                        params={"group_id": group_id},
                    ).all()
                ]
                for passage in passages:
                    passage["ContentHtml"] = renumber_passage(
                        passage["ContentHtml"], group_mapping
                    )
                group["passages"] = passages
                group["Title"] = renumber_group_title(group["Title"], group_mapping)

                rendered_questions = []
                for question in question_rows:
                    rendered_questions.append(
                        build_attempt_question(
                            session,
                            question,
                            part,
                            rng,
                            original_to_display[question["QuestionNo"]],
                            stored.get(question["Id"]),
                        )
                    )
                group["questions"] = rendered_questions
                part["groups"].append(group)

        rendered_parts.append(part)

    for part in rendered_parts:
        question_list = list(part["questions"])
        for group in part["groups"]:
            question_list.extend(group["questions"])
        for question in question_list:
            display_no_value = question["display_no"]
            question.pop("_question_no")
            original_question_id = question.pop("_question_id")
            option_order = question.pop("option_order")
            if stored:
                continue
            session.exec(
                text("""
                INSERT INTO AttemptAnswers
                    (AttemptId, QuestionId, DisplayNo, OptionOrder, SelectedLabel, IsCorrect)
                VALUES (:attempt_id, :question_id, :display_no, :option_order, NULL, NULL)
            """),
                params={
                    "attempt_id": attempt_id,
                    "question_id": original_question_id,
                    "display_no": display_no_value,
                    "option_order": option_order,
                },
            )

    session.commit()
    for part in rendered_parts:
        for group in part["groups"]:
            for question in group["questions"]:
                question.pop("_question_no", None)
                question.pop("_question_id", None)
        for question in part["questions"]:
            question.pop("_question_no", None)
            question.pop("_question_id", None)

    return {
        "attempt_id": attempt_id,
        "exam": {
            "id": exam.Id,
            "title": exam.Title,
            "duration_minutes": exam.DurationMinutes,
        },
        "started_at": started.isoformat(timespec="milliseconds") + "Z",
        "deadline_at": deadline.isoformat(timespec="milliseconds") + "Z",
        "parts": rendered_parts,
        "saved_answers": saved_answers,
    }


def to_display_label(original: str | None, option_order: str) -> str | None:
    """Đổi nhãn gốc trong CSDL sang nhãn sinh viên đã thấy sau khi đảo phương án."""
    if original is None:
        return None
    return "ABCD"[option_order.index(original)]


def build_attempt_question(
    session: SessionDep,
    question: dict,
    part: dict,
    rng: random.Random,
    display_no: int,
    saved: tuple[int, str] | None = None,
) -> dict:
    option_rows = session.exec(
        text("""
        SELECT Label, Content FROM Options WHERE QuestionId=:question_id ORDER BY Label
    """),
        params={"question_id": question["Id"]},
    ).all()
    labels = [row.Label for row in option_rows]
    question_shuffle = question.get("ShuffleAnswers")
    should_shuffle = (
        bool(part["ShuffleAnswers"])
        if question_shuffle is None
        else bool(question_shuffle)
    )

    if saved:
        labels = list(saved[1])
    elif should_shuffle:
        rng.shuffle(labels)

    content_by_label = {row.Label: row.Content for row in option_rows}
    return {
        "id": question["Id"],
        "_question_id": question["Id"],
        "_question_no": question["QuestionNo"],
        "display_no": display_no,
        "content": question["Content"],
        "options": [
            {"display_label": label_order, "content": content_by_label[original_label]}
            for label_order, original_label in zip("ABCD", labels, strict=True)
        ],
        "option_order": "".join(labels),
    }


def renumber_passage(html: str, mapping: dict[int, int]) -> str:
    def replace(match):
        original = int(match.group(1))
        return f'data-q="{mapping.get(original, original)}"'

    return re.sub(r'data-q="(\d+)"', replace, html)


def renumber_group_title(title: str, mapping: dict[int, int]) -> str:
    if not mapping:
        return title
    match = re.search(r"\b(\d+)\s*[-–]\s*(\d+)\b", title)
    if not match:
        return title
    display_start = min(mapping.values())
    display_end = max(mapping.values())
    return (
        title[: match.start()] + f"{display_start}-{display_end}" + title[match.end() :]
    )


@router.put("/attempts/{attempt_id}/answers")
def save_answers(
    attempt_id: int,
    payload: SubmitInput,
    session: SessionDep,
    current_user: CurrentUser,
) -> dict:
    attempt = session.exec(
        text("""
        SELECT Id, UserId, SubmittedAt, DeadlineAt
        FROM Attempts WHERE Id=:attempt_id
    """),
        params={"attempt_id": attempt_id},
    ).one_or_none()
    if not attempt:
        raise HTTPException(status_code=404, detail="Không tìm thấy lượt thi")
    if str(attempt.UserId).lower() != str(current_user.id).lower():
        raise HTTPException(status_code=403, detail="Không có quyền sửa lượt thi này")
    if attempt.SubmittedAt is not None:
        raise HTTPException(status_code=409, detail="Bài thi đã nộp")
    now = datetime.now(UTC).replace(tzinfo=None)
    if now > attempt.DeadlineAt + timedelta(seconds=5):
        raise HTTPException(status_code=409, detail="Đã hết giờ")

    for answer in payload.answers:
        if answer.selected_label is not None:
            label = answer.selected_label.strip().upper()
            if label not in ("A", "B", "C", "D"):
                raise HTTPException(
                    status_code=400, detail="Đáp án phải là A, B, C hoặc D"
                )
        else:
            label = None

        row = session.exec(
            text("""
            SELECT OptionOrder FROM AttemptAnswers
            WHERE AttemptId=:attempt_id AND QuestionId=:question_id
        """),
            params={"attempt_id": attempt_id, "question_id": answer.question_id},
        ).one_or_none()
        if not row:
            raise HTTPException(
                status_code=404, detail=f"Không tìm thấy câu {answer.question_id}"
            )
        original_label = None
        if label is not None:
            index = "ABCD".index(label)
            original_label = row.OptionOrder[index]
        session.exec(
            text("""
            UPDATE AttemptAnswers SET SelectedLabel=:selected
            WHERE AttemptId=:attempt_id AND QuestionId=:question_id
        """),
            params={
                "attempt_id": attempt_id,
                "question_id": answer.question_id,
                "selected": original_label,
            },
        )
    session.commit()
    return {"saved": len(payload.answers)}


def grade_attempt(session: SessionDep, attempt_id: int, submitted_at: datetime) -> dict:
    """Chấm một lượt từ đáp án đã lưu trong CSDL; người gọi tự commit."""
    answer_rows = session.exec(
        text("""
        SELECT aa.QuestionId, aa.DisplayNo, aa.SelectedLabel,
               aa.OptionOrder, q.CorrectLabel, q.Hint, q.QuestionNo
        FROM AttemptAnswers aa
        JOIN Questions q ON q.Id=aa.QuestionId
        WHERE aa.AttemptId=:attempt_id
        ORDER BY aa.DisplayNo
    """),
        params={"attempt_id": attempt_id},
    ).all()

    correct = 0
    wrong = 0
    skipped = 0
    results = []
    for row in answer_rows:
        is_correct = (
            row.SelectedLabel == row.CorrectLabel
            if row.SelectedLabel is not None
            else False
        )
        if row.SelectedLabel is None:
            skipped += 1
        elif is_correct:
            correct += 1
        else:
            wrong += 1
        session.exec(
            text("""
            UPDATE AttemptAnswers SET IsCorrect=:is_correct
            WHERE AttemptId=:attempt_id AND QuestionId=:question_id
        """),
            params={
                "attempt_id": attempt_id,
                "question_id": row.QuestionId,
                "is_correct": 1
                if is_correct
                else (0 if row.SelectedLabel is not None else None),
            },
        )
        results.append(
            {
                "question_id": row.QuestionId,
                "display_no": row.DisplayNo,
                "original_no": row.QuestionNo,
                "selected_label": to_display_label(row.SelectedLabel, row.OptionOrder),
                "correct_label": to_display_label(row.CorrectLabel, row.OptionOrder),
                "is_correct": is_correct,
                "hint": row.Hint,
            }
        )

    session.exec(
        text("""
        UPDATE Attempts SET SubmittedAt=:submitted_at,
            CorrectCount=:correct_count, WrongCount=:wrong_count, SkippedCount=:skipped_count
        WHERE Id=:attempt_id
    """),
        params={
            "attempt_id": attempt_id,
            "submitted_at": submitted_at,
            "correct_count": correct,
            "wrong_count": wrong,
            "skipped_count": skipped,
        },
    )
    return {
        "attempt_id": attempt_id,
        "correct": correct,
        "wrong": wrong,
        "skipped": skipped,
        "total": correct + wrong + skipped,
        "results": results,
    }


def submit_expired_attempts(
    session: SessionDep, exam_id: int, user_id: object | None = None
) -> None:
    """Tự nộp các lượt đã quá giờ (ví dụ app bị tắt trước khi hết giờ)."""
    cutoff = datetime.now(UTC).replace(tzinfo=None) - timedelta(seconds=5)
    query = """
        SELECT Id, DeadlineAt FROM Attempts
        WHERE ExamId=:exam_id AND SubmittedAt IS NULL AND DeadlineAt < :cutoff
    """
    params = {"exam_id": exam_id, "cutoff": cutoff}
    if user_id is not None:
        query += " AND UserId=:user_id"
        params["user_id"] = user_id
    expired = session.exec(text(query), params=params).all()
    for attempt in expired:
        grade_attempt(session, attempt.Id, attempt.DeadlineAt)
    if expired:
        session.commit()


@router.post("/attempts/{attempt_id}/submit")
def submit_attempt(
    attempt_id: int,
    payload: SubmitInput,
    session: SessionDep,
    current_user: CurrentUser,
) -> dict:
    attempt = session.exec(
        text("""
        SELECT Id, ExamId, UserId, SubmittedAt, DeadlineAt
        FROM Attempts WHERE Id=:attempt_id
    """),
        params={"attempt_id": attempt_id},
    ).one_or_none()
    if not attempt:
        raise HTTPException(status_code=404, detail="Không tìm thấy lượt thi")
    if str(attempt.UserId).lower() != str(current_user.id).lower():
        raise HTTPException(status_code=403, detail="Không có quyền nộp lượt thi này")
    if attempt.SubmittedAt is not None:
        raise HTTPException(status_code=409, detail="Bài thi đã nộp")

    now = datetime.now(UTC).replace(tzinfo=None)
    deadline = attempt.DeadlineAt
    is_late = now > deadline + timedelta(seconds=5)
    submitted_at = deadline if is_late else now

    if not is_late:
        for answer in payload.answers:
            row = session.exec(
                text("""
                SELECT OptionOrder FROM AttemptAnswers
                WHERE AttemptId=:attempt_id AND QuestionId=:question_id
            """),
                params={"attempt_id": attempt_id, "question_id": answer.question_id},
            ).one_or_none()
            if not row:
                raise HTTPException(
                    status_code=404, detail=f"Không tìm thấy câu {answer.question_id}"
                )
            original_label = None
            if answer.selected_label is not None:
                label = answer.selected_label.strip().upper()
                if label not in ("A", "B", "C", "D"):
                    raise HTTPException(
                        status_code=400, detail="Đáp án phải là A, B, C hoặc D"
                    )
                index = "ABCD".index(label)
                original_label = row.OptionOrder[index]
            session.exec(
                text("""
                UPDATE AttemptAnswers SET SelectedLabel=:selected
                WHERE AttemptId=:attempt_id AND QuestionId=:question_id
            """),
                params={
                    "attempt_id": attempt_id,
                    "question_id": answer.question_id,
                    "selected": original_label,
                },
            )

    result = grade_attempt(session, attempt_id, submitted_at)
    session.commit()
    return result


@router.get("/attempts/{attempt_id}/result")
def get_result(attempt_id: int, session: SessionDep, current_user: CurrentUser) -> dict:
    attempt = session.exec(
        text("""
        SELECT Id, ExamId, UserId, SubmittedAt, CorrectCount, WrongCount, SkippedCount
        FROM Attempts WHERE Id=:attempt_id
    """),
        params={"attempt_id": attempt_id},
    ).one_or_none()
    if not attempt:
        raise HTTPException(status_code=404, detail="Không tìm thấy lượt thi")
    if str(attempt.UserId).lower() != str(current_user.id).lower():
        raise HTTPException(status_code=403, detail="Không có quyền xem lượt thi này")
    if attempt.SubmittedAt is None:
        raise HTTPException(status_code=409, detail="Bài thi chưa nộp")
    rows = session.exec(
        text("""
        SELECT aa.QuestionId, aa.DisplayNo, aa.SelectedLabel, q.CorrectLabel,
               q.Hint, q.QuestionNo, aa.IsCorrect, aa.OptionOrder
        FROM AttemptAnswers aa JOIN Questions q ON q.Id=aa.QuestionId
        WHERE aa.AttemptId=:attempt_id ORDER BY aa.DisplayNo
    """),
        params={"attempt_id": attempt_id},
    ).all()
    return {
        "attempt_id": attempt_id,
        "correct": attempt.CorrectCount,
        "wrong": attempt.WrongCount,
        "skipped": attempt.SkippedCount,
        "results": [
            {
                "question_id": r.QuestionId,
                "display_no": r.DisplayNo,
                "original_no": r.QuestionNo,
                "selected_label": to_display_label(r.SelectedLabel, r.OptionOrder),
                "correct_label": to_display_label(r.CorrectLabel, r.OptionOrder),
                "is_correct": bool(r.IsCorrect),
                "hint": r.Hint,
            }
            for r in rows
        ],
    }


@router.get("/{exam_id}/statistics")
def exam_statistics(
    exam_id: int,
    session: SessionDep,
    superuser: User = Depends(get_current_active_superuser),
) -> dict:
    del superuser
    submit_expired_attempts(session, exam_id)
    summary = session.exec(
        text("""
        SELECT COUNT(*) AS AttemptCount,
               AVG(CAST(CorrectCount AS FLOAT)) AS AvgCorrect
        FROM Attempts
        WHERE ExamId=:exam_id AND SubmittedAt IS NOT NULL
    """),
        params={"exam_id": exam_id},
    ).one()
    top_wrong = session.exec(
        text("""
        SELECT TOP 10 q.QuestionNo, q.Content, COUNT(*) AS WrongCount
        FROM AttemptAnswers aa
        JOIN Attempts a ON a.Id=aa.AttemptId
        JOIN Questions q ON q.Id=aa.QuestionId
        WHERE a.ExamId=:exam_id AND a.SubmittedAt IS NOT NULL
          AND aa.SelectedLabel IS NOT NULL AND aa.IsCorrect=0
        GROUP BY q.Id, q.QuestionNo, q.Content
        ORDER BY WrongCount DESC, q.QuestionNo
    """),
        params={"exam_id": exam_id},
    ).all()
    return {
        "attempt_count": summary.AttemptCount,
        "average_correct": float(summary.AvgCorrect or 0),
        "top_wrong": [dict(r._mapping) for r in top_wrong],
    }
