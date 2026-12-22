from io import BytesIO
from pathlib import Path
from zipfile import ZipFile

from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlmodel import Session

from app.api.routes.exams import renumber_group_title, sanitize_html

WORD_DIR = Path(__file__).resolve().parents[6] / "giai_doan_1" / "output"
VALID_WORD = WORD_DIR / "2386400035_TOEIC_Test04.docx"


def test_upload_valid_word(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        response = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    assert response.status_code == 200
    assert response.json()["status"] == "draft"


def test_upload_invalid_word_does_not_save(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    response = client.post(
        "/api/v1/exams/upload",
        headers=superuser_token_headers,
        files={
            "file": (
                "invalid.docx",
                b"not a zip docx",
                "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            )
        },
    )
    assert response.status_code == 422
    assert isinstance(response.json()["detail"]["errors"], list)


def test_upload_malformed_docx_zip_returns_errors(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    malformed = BytesIO()
    with ZipFile(malformed, "w") as archive:
        archive.writestr("[Content_Types].xml", "<broken>")
    response = client.post(
        "/api/v1/exams/upload",
        headers=superuser_token_headers,
        files={
            "file": (
                "malformed.docx",
                malformed.getvalue(),
                "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            )
        },
    )
    assert response.status_code == 422
    assert isinstance(response.json()["detail"]["errors"], list)


def test_draft_exam_cannot_be_started(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    response = client.post(
        f"/api/v1/exams/{exam_id}/start",
        headers=superuser_token_headers,
    )
    assert response.status_code == 409


def test_publish_start_submit_and_shuffle(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    publish = client.post(
        f"/api/v1/exams/{exam_id}/publish",
        headers=superuser_token_headers,
    )
    assert publish.status_code == 200

    start = client.post(
        f"/api/v1/exams/{exam_id}/start",
        headers=superuser_token_headers,
    )
    assert start.status_code == 200
    attempt = start.json()
    assert len(attempt["parts"]) == 3

    all_answers = []
    for part in attempt["parts"]:
        all_answers.extend(part["questions"])
        for group in part["groups"]:
            all_answers.extend(group["questions"])
    assert len(all_answers) == 100
    for part in attempt["parts"]:
        for group in part["groups"]:
            displays = [question["display_no"] for question in group["questions"]]
            if displays:
                assert f"{min(displays)}-{max(displays)}" in group["Title"]
    assert all("option_order" not in question for question in all_answers)

    submit = client.post(
        f"/api/v1/exams/attempts/{attempt['attempt_id']}/submit",
        headers=superuser_token_headers,
        json={"answers": []},
    )
    assert submit.status_code == 200
    assert submit.json()["skipped"] == 100


def test_html_sanitizer_keeps_structure_and_removes_handlers() -> None:
    source = '<p>Hello<br><b>bold</b></p><img src="https://example.com/a.png" onerror="alert(1)"><span class="blank" data-q="131"></span><script>alert(1)</script>'
    cleaned = sanitize_html(source)
    assert "<p>Hello<br><b>bold</b></p>" in cleaned
    assert '<span class="blank" data-q="131"></span>' in cleaned
    assert "onerror" not in cleaned
    assert "<script" not in cleaned


def test_group_title_range_uses_display_mapping() -> None:
    title = renumber_group_title(
        "Questions 131-135 refer to the e-mail.",
        {131: 149, 132: 150, 133: 151, 134: 152, 135: 153},
    )
    assert title == "Questions 149-153 refer to the e-mail."


def test_closed_exam_cannot_be_published(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    close = client.post(
        f"/api/v1/exams/{exam_id}/close", headers=superuser_token_headers
    )
    assert close.status_code == 200
    publish = client.post(
        f"/api/v1/exams/{exam_id}/publish", headers=superuser_token_headers
    )
    assert publish.status_code == 409


def test_title_null_is_rejected(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    response = client.patch(
        f"/api/v1/exams/{exam_id}",
        headers=superuser_token_headers,
        json={"title": None},
    )
    assert response.status_code == 400


def test_null_content_and_duration_are_rejected(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    response = client.patch(
        f"/api/v1/exams/{exam_id}",
        headers=superuser_token_headers,
        json={"duration_minutes": None},
    )
    assert response.status_code == 400

    preview = client.get(
        f"/api/v1/exams/{exam_id}", headers=superuser_token_headers
    ).json()
    question_id = preview["parts"][0]["questions"][0]["Id"]
    content_response = client.patch(
        f"/api/v1/exams/questions/{question_id}",
        headers=superuser_token_headers,
        json={"content": None},
    )
    assert content_response.status_code == 400


def test_group_title_can_be_updated(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    preview = client.get(
        f"/api/v1/exams/{upload.json()['id']}",
        headers=superuser_token_headers,
    ).json()
    group_id = preview["parts"][1]["groups"][0]["Id"]
    response = client.patch(
        f"/api/v1/exams/groups/{group_id}",
        headers=superuser_token_headers,
        json={"title": "Câu hỏi nhóm đã sửa"},
    )
    assert response.status_code == 200


def test_question_shuffle_can_inherit_part_default(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    preview = client.get(
        f"/api/v1/exams/{exam_id}", headers=superuser_token_headers
    ).json()
    inherited = next(
        (part, question)
        for part in preview["parts"]
        for question in part["questions"]
        + [question for group in part["groups"] for question in group["questions"]]
        if question["ShuffleAnswers"] is None
    )
    part, question = inherited

    part_response = client.patch(
        f"/api/v1/exams/parts/{part['Id']}",
        headers=superuser_token_headers,
        json={"shuffle_answers": True},
    )
    question_response = client.patch(
        f"/api/v1/exams/questions/{question['Id']}",
        headers=superuser_token_headers,
        json={"shuffle_a": None},
    )

    assert part_response.status_code == 200
    assert question_response.status_code == 200
    updated = client.get(
        f"/api/v1/exams/{exam_id}", headers=superuser_token_headers
    ).json()
    updated_part = next(
        candidate for candidate in updated["parts"] if candidate["Id"] == part["Id"]
    )
    updated_question = next(
        candidate
        for candidate in updated_part["questions"]
        + [
            question
            for group in updated_part["groups"]
            for question in group["questions"]
        ]
        if candidate["Id"] == question["Id"]
    )
    assert updated_part["ShuffleAnswers"] in (True, 1)
    assert updated_question["ShuffleAnswers"] is None


def test_plain_text_fields_keep_apostrophes(
    client: TestClient, superuser_token_headers: dict[str, str]
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    preview = client.get(
        f"/api/v1/exams/{exam_id}", headers=superuser_token_headers
    ).json()
    part = preview["parts"][0]
    question = part["questions"][0]
    client.patch(
        f"/api/v1/exams/questions/{question['Id']}",
        headers=superuser_token_headers,
        json={
            "options": {
                "A": "machine's",
                "B": "option b",
                "C": "option c",
                "D": "option d",
            }
        },
    )
    client.patch(
        f"/api/v1/exams/parts/{part['Id']}",
        headers=superuser_token_headers,
        json={"direction": "Read the students' instructions."},
    )
    changed = client.get(
        f"/api/v1/exams/{exam_id}", headers=superuser_token_headers
    ).json()
    assert changed["parts"][0]["questions"][0]["options"][0]["Content"] == "machine's"
    assert changed["parts"][0]["Direction"] == "Read the students' instructions."


def test_scoring_uses_permuted_answers_and_hides_order(
    client: TestClient,
    superuser_token_headers: dict[str, str],
    db: Session,
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    client.post(f"/api/v1/exams/{exam_id}/publish", headers=superuser_token_headers)
    attempt = client.post(
        f"/api/v1/exams/{exam_id}/start",
        headers=superuser_token_headers,
    ).json()
    questions = [
        question
        for part in attempt["parts"]
        for question in part["questions"]
        + [question for group in part["groups"] for question in group["questions"]]
    ]
    assert len(questions) == 100
    assert all("option_order" not in question for question in questions)
    preview = client.get(
        f"/api/v1/exams/{exam_id}", headers=superuser_token_headers
    ).json()
    preview_questions = {
        question["QuestionNo"]: question
        for part in preview["parts"]
        for question in part["questions"]
        + [question for group in part["groups"] for question in group["questions"]]
    }
    attempt_questions = {question["id"]: question for question in questions}
    for question_no in (157, 163, 194):
        source = preview_questions[question_no]
        rendered = attempt_questions[source["Id"]]
        assert [option["content"] for option in rendered["options"]] == [
            option["Content"] for option in source["options"]
        ]

    rows = db.exec(
        text("""
        SELECT aa.QuestionId, aa.OptionOrder, q.CorrectLabel
        FROM AttemptAnswers aa JOIN Questions q ON q.Id=aa.QuestionId
        WHERE aa.AttemptId=:attempt_id
    """),
        params={"attempt_id": attempt["attempt_id"]},
    ).all()
    answers = [
        {
            "question_id": row.QuestionId,
            "selected_label": "ABCD"[row.OptionOrder.index(row.CorrectLabel)],
        }
        for row in rows
    ]
    response = client.post(
        f"/api/v1/exams/attempts/{attempt['attempt_id']}/submit",
        headers=superuser_token_headers,
        json={"answers": answers},
    )
    assert response.status_code == 200
    assert response.json()["correct"] == 100
    assert response.json()["wrong"] == 0


def test_late_submit_grades_saved_answers_and_ignores_payload(
    client: TestClient,
    superuser_token_headers: dict[str, str],
    db: Session,
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    client.post(f"/api/v1/exams/{exam_id}/publish", headers=superuser_token_headers)
    attempt = client.post(
        f"/api/v1/exams/{exam_id}/start",
        headers=superuser_token_headers,
    ).json()
    rows = db.exec(
        text("""
        SELECT aa.QuestionId, aa.OptionOrder, q.CorrectLabel
        FROM AttemptAnswers aa JOIN Questions q ON q.Id=aa.QuestionId
        WHERE aa.AttemptId=:attempt_id
    """),
        params={"attempt_id": attempt["attempt_id"]},
    ).all()
    correct_answers = [
        {
            "question_id": row.QuestionId,
            "selected_label": "ABCD"[row.OptionOrder.index(row.CorrectLabel)],
        }
        for row in rows
    ]
    save = client.put(
        f"/api/v1/exams/attempts/{attempt['attempt_id']}/answers",
        headers=superuser_token_headers,
        json={"answers": correct_answers},
    )
    assert save.status_code == 200
    db.exec(
        text(
            "UPDATE Attempts SET DeadlineAt=DATEADD(hour, -1, SYSUTCDATETIME()) WHERE Id=:attempt_id"
        ),
        params={"attempt_id": attempt["attempt_id"]},
    )
    db.commit()
    response = client.post(
        f"/api/v1/exams/attempts/{attempt['attempt_id']}/submit",
        headers=superuser_token_headers,
        json={"answers": []},
    )
    assert response.status_code == 200
    assert response.json()["correct"] == 100
    assert response.json()["skipped"] == 0


def test_restart_resumes_open_attempt_with_saved_answers(
    client: TestClient,
    superuser_token_headers: dict[str, str],
    db: Session,
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    client.post(f"/api/v1/exams/{exam_id}/publish", headers=superuser_token_headers)
    start_url = f"/api/v1/exams/{exam_id}/start"
    first = client.post(start_url, headers=superuser_token_headers).json()
    assert first["saved_answers"] == []
    question = first["parts"][1]["groups"][0]["questions"][0]
    answer = {"question_id": question["id"], "selected_label": "C"}
    attempt_url = f"/api/v1/exams/attempts/{first['attempt_id']}"
    client.put(
        f"{attempt_url}/answers",
        headers=superuser_token_headers,
        json={"answers": [answer]},
    )

    second = client.post(start_url, headers=superuser_token_headers).json()
    assert second["attempt_id"] == first["attempt_id"]
    assert second["deadline_at"] == first["deadline_at"]
    assert second["parts"] == first["parts"]
    assert second["saved_answers"] == [answer]

    submitted = client.post(
        f"{attempt_url}/submit",
        headers=superuser_token_headers,
        json={"answers": [answer]},
    ).json()
    reviewed = client.get(f"{attempt_url}/result", headers=superuser_token_headers)
    for results in (submitted["results"], reviewed.json()["results"]):
        item = next(r for r in results if r["question_id"] == question["id"])
        assert item["selected_label"] == "C"
        order = db.exec(
            text(
                "SELECT aa.OptionOrder, q.CorrectLabel FROM AttemptAnswers aa "
                "JOIN Questions q ON q.Id=aa.QuestionId "
                "WHERE aa.AttemptId=:a AND aa.QuestionId=:q"
            ),
            params={"a": first["attempt_id"], "q": question["id"]},
        ).one()
        assert (
            item["correct_label"] == "ABCD"[order.OptionOrder.index(order.CorrectLabel)]
        )

    third = client.post(start_url, headers=superuser_token_headers).json()
    assert third["attempt_id"] != first["attempt_id"]


def test_expired_unsubmitted_attempt_is_graded_for_statistics(
    client: TestClient,
    superuser_token_headers: dict[str, str],
    db: Session,
) -> None:
    with VALID_WORD.open("rb") as word_file:
        upload = client.post(
            "/api/v1/exams/upload",
            headers=superuser_token_headers,
            files={
                "file": (
                    VALID_WORD.name,
                    word_file,
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                )
            },
        )
    exam_id = upload.json()["id"]
    client.post(f"/api/v1/exams/{exam_id}/publish", headers=superuser_token_headers)
    start_url = f"/api/v1/exams/{exam_id}/start"
    statistics_url = f"/api/v1/exams/{exam_id}/statistics"
    attempt = client.post(start_url, headers=superuser_token_headers).json()
    question = attempt["parts"][0]["questions"][0]
    client.put(
        f"/api/v1/exams/attempts/{attempt['attempt_id']}/answers",
        headers=superuser_token_headers,
        json={"answers": [{"question_id": question["id"], "selected_label": "A"}]},
    )
    before = client.get(statistics_url, headers=superuser_token_headers).json()
    assert before["attempt_count"] == 0

    db.exec(
        text(
            "UPDATE Attempts SET DeadlineAt=DATEADD(hour, -1, SYSUTCDATETIME()) "
            "WHERE Id=:attempt_id"
        ),
        params={"attempt_id": attempt["attempt_id"]},
    )
    db.commit()
    after = client.get(statistics_url, headers=superuser_token_headers).json()
    assert after["attempt_count"] == 1
    result = client.get(
        f"/api/v1/exams/attempts/{attempt['attempt_id']}/result",
        headers=superuser_token_headers,
    ).json()
    assert result["correct"] + result["wrong"] == 1
    assert result["skipped"] == 99
