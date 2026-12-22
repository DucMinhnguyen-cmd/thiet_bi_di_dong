# -*- coding: utf-8 -*-
"""
Bộ đọc + kiểm tra file Word đề TOEIC có tag (bản mẫu - sẽ đưa vào backend ở giai đoạn 2).

Cách dùng:
    python kiem_tra_file_word.py <file.docx> <MSSV> [file_ket_qua.json]

- Nếu file SAI định dạng: in danh sách lỗi, thoát mã 1, KHÔNG xuất JSON
  (mô phỏng yêu cầu "hủy bỏ toàn bộ, không lưu vào CSDL").
- Nếu file ĐÚNG: xuất cấu trúc đề ra JSON (dữ liệu sẽ lưu vào CSDL).
"""
import base64
import html
import json
import re
import sys

from docx import Document
from docx.oxml.ns import qn
from docx.table import Table
from docx.text.paragraph import Paragraph

TAG_AT_START = re.compile(r"^\s*\[([A-Za-z0-9]+)_([A-Z][A-Z0-9_]*)\]\s*(.*)$", re.S)
ANY_TAG = re.compile(r"\[([A-Za-z0-9]+)_([A-Z][A-Z0-9_]*)\]")
SIMPLE_TAGS = {
    "EXAM_TITLE", "EXAM_TIME", "EXAM_DESC", "PART", "DIRECTION",
    "SHUFFLE_Q", "SHUFFLE_A", "GROUP", "GROUP_END", "PASSAGE", "PASSAGE_END",
    "A", "B", "C", "D", "KEY", "HINT",
}
QUESTION_RE = re.compile(r"^Q_(\d+)$")
BLANK_RE = re.compile(r"^BLANK_(\d+)$")
VALID_PARTS = (5, 6, 7)
FIRST_QUESTION = 101


class ParseError(Exception):
    pass


def iter_blocks(doc):
    """Duyệt đoạn văn và bảng theo đúng thứ tự xuất hiện trong file."""
    for child in doc.element.body.iterchildren():
        if child.tag.endswith("}p"):
            yield Paragraph(child, doc)
        elif child.tag.endswith("}tbl"):
            yield Table(child, doc)


class ExamParser:
    def __init__(self, prefix):
        self.prefix = prefix
        self.errors = []
        self.exam = {"title": None, "time": None, "desc": None, "parts": []}
        self.part = None
        self.group = None
        self.passage = None
        self.q = None          # câu hỏi đang đọc
        self.q_stage = None    # bước tiếp theo mong đợi của câu hỏi
        self.expected_num = FIRST_QUESTION
        self.all_numbers = []
        self.line = 0

    # ------------------------------------------------------------------ util
    def err(self, msg):
        self.errors.append(f"Đoạn {self.line}: {msg}")

    def check_prefixes(self, text):
        for m in ANY_TAG.finditer(text):
            if m.group(1) != self.prefix:
                self.err(f"Tag [{m.group(1)}_{m.group(2)}] sai mã sinh viên "
                         f"(phải là {self.prefix}).")

    @staticmethod
    def yes_no(value):
        v = value.strip().upper()
        if v in ("YES", "NO"):
            return v == "YES"
        return None

    # --------------------------------------------------------------- passage
    def images_to_html(self, paragraph):
        """Ảnh chèn trong đoạn văn -> thẻ <img> dạng data URI."""
        out = []
        for blip in paragraph._p.iter(qn("a:blip")):
            rid = blip.get(qn("r:embed"))
            if not rid:
                self.err("Ảnh phải được chèn vào file (không dùng ảnh liên kết).")
                continue
            part = paragraph.part.related_parts[rid]
            if part.content_type not in ("image/png", "image/jpeg", "image/gif"):
                self.err(f"Ảnh định dạng {part.content_type} không hỗ trợ (dùng PNG/JPG/GIF).")
                continue
            data = base64.b64encode(part.blob).decode("ascii")
            out.append(f'<img src="data:{part.content_type};base64,{data}">')
        return "".join(out)

    def runs_to_html(self, paragraph):
        out = []
        for run in paragraph.runs:
            t = html.escape(run.text).replace("\n", "<br>")
            if run.bold and t.strip():
                t = f"<b>{t}</b>"
            out.append(t)
        text = "".join(out)

        # đổi tag BLANK thành thẻ HTML; tag khác trong bài đọc là lỗi
        def repl(m):
            name = m.group(2)
            b = BLANK_RE.match(name)
            if b:
                n = int(b.group(1))
                self.passage["blanks"].append(n)
                return f'<span class="blank" data-q="{n}"></span>'
            self.err(f"Tag [{m.group(1)}_{name}] không được đặt trong bài đọc "
                     f"(thiếu [{self.prefix}_PASSAGE_END]?).")
            return ""

        # tag bị Word cắt thành nhiều run -> lọc theo text gộp, bỏ thẻ <b> trước
        plain = re.sub(r"</?b>", "", text)
        if ANY_TAG.search(plain):
            text = ANY_TAG.sub(repl, plain)
        text = text if text.strip() else ""
        text += self.images_to_html(paragraph)
        return f"<p>{text}</p>" if text else ""

    def table_to_html(self, table):
        rows = []
        for row in table.rows:
            cells = "".join(
                f"<td>{html.escape(c.text).replace(chr(10), '<br>')}</td>" for c in row.cells)
            rows.append(f"<tr>{cells}</tr>")
        return "<table>" + "".join(rows) + "</table>"

    # -------------------------------------------------------------- question
    def finish_question(self):
        if self.q is None:
            return
        q = self.q
        missing = [x for x in ("A", "B", "C", "D") if x not in q["options"]]
        if missing:
            self.errors.append(f"Câu {q['num']}: thiếu đáp án {', '.join(missing)}.")
        if q["key"] is None:
            self.errors.append(f"Câu {q['num']}: thiếu tag [{self.prefix}_KEY] (đáp án đúng).")
        if not q["hint"]:
            self.errors.append(f"Câu {q['num']}: thiếu tag [{self.prefix}_HINT] (gợi ý).")
        if self.part and self.part["part"] == 5 and not q["text"].strip():
            self.errors.append(f"Câu {q['num']}: Part 5 phải có nội dung câu hỏi.")
        self.q = None
        self.q_stage = None

    def start_question(self, num, text):
        self.finish_question()
        if self.part is None:
            self.err(f"Câu {num} nằm ngoài Part.")
            return
        if self.part["shuffle_q"] is None or self.part["shuffle_a"] is None:
            self.err(f"Part {self.part['part']} thiếu [{self.prefix}_SHUFFLE_Q] hoặc "
                     f"[{self.prefix}_SHUFFLE_A] trước câu hỏi đầu tiên.")
        if num != self.expected_num:
            self.err(f"Sai số thứ tự câu: gặp câu {num}, mong đợi câu {self.expected_num}.")
        self.expected_num = num + 1
        self.all_numbers.append(num)

        q = {"num": num, "text": text, "options": {}, "key": None, "hint": "",
             "shuffle_a": None}
        if self.part["part"] == 5:
            if self.group is not None:
                self.err("Part 5 không dùng nhóm câu hỏi (GROUP).")
            self.part["questions"].append(q)
        else:
            if self.group is None:
                self.err(f"Câu {num} (Part {self.part['part']}) phải nằm trong "
                         f"[{self.prefix}_GROUP] ... [{self.prefix}_GROUP_END].")
                return
            if self.passage is not None:
                self.err(f"Câu {num} nằm trong bài đọc (thiếu [{self.prefix}_PASSAGE_END]).")
                self.passage = None
            if not self.group["passages"]:
                self.err(f"Nhóm '{self.group['title']}' chưa có bài đọc trước câu {num}.")
            self.group["questions"].append(q)
        self.q = q
        self.q_stage = "A"

    def question_tag(self, name, value):
        order = ["A", "B", "C", "D", "KEY", "HINT", "SHUFFLE_A"]
        if self.q is None:
            self.err(f"Tag [{self.prefix}_{name}] không thuộc câu hỏi nào.")
            return
        if self.q_stage is None or order.index(name) < order.index(self.q_stage):
            self.err(f"Câu {self.q['num']}: tag {name} bị lặp hoặc sai thứ tự "
                     f"(thứ tự đúng: Q, A, B, C, D, KEY, HINT, [SHUFFLE_A]).")
            return
        if name in "ABCD" and name != self.q_stage:
            self.err(f"Câu {self.q['num']}: thiếu đáp án {self.q_stage} trước {name}.")

        if name in "ABCD":
            if not value.strip():
                self.err(f"Câu {self.q['num']}: đáp án {name} rỗng.")
            self.q["options"][name] = value.strip()
        elif name == "KEY":
            v = value.strip().upper()
            if v not in ("A", "B", "C", "D"):
                self.err(f"Câu {self.q['num']}: đáp án đúng '{value}' không hợp lệ (A/B/C/D).")
            else:
                self.q["key"] = v
        elif name == "HINT":
            self.q["hint"] = value.strip()
        elif name == "SHUFFLE_A":
            b = self.yes_no(value)
            if b is None:
                self.err(f"Câu {self.q['num']}: SHUFFLE_A phải là YES hoặc NO.")
            self.q["shuffle_a"] = b
        nxt = order.index(name) + 1
        self.q_stage = order[nxt] if nxt < len(order) else None

    # ----------------------------------------------------------------- group
    def finish_group(self):
        g = self.group
        if g is None:
            return
        if not g["passages"]:
            self.errors.append(f"Nhóm '{g['title']}': không có bài đọc.")
        if not g["questions"]:
            self.errors.append(f"Nhóm '{g['title']}': không có câu hỏi.")
        if self.part["part"] == 6:
            blanks = [b for p in g["passages"] for b in p["blanks"]]
            nums = [q["num"] for q in g["questions"]]
            for n in nums:
                if n not in blanks:
                    self.errors.append(f"Part 6 - câu {n}: không có chỗ trống "
                                       f"[{self.prefix}_BLANK_{n}] trong bài đọc.")
            for b in blanks:
                if b not in nums:
                    self.errors.append(f"Part 6 - chỗ trống {b} không có câu hỏi tương ứng trong nhóm.")
        self.group = None

    # ------------------------------------------------------------------ main
    def handle_tag(self, name, value):
        qm = QUESTION_RE.match(name)
        if qm:
            self.start_question(int(qm.group(1)), value.strip())
            return
        if name not in SIMPLE_TAGS:
            self.err(f"Tag lạ [{self.prefix}_{name}].")
            return

        if name in ("A", "B", "C", "D", "KEY", "HINT"):
            self.question_tag(name, value)
            return
        if name == "SHUFFLE_A" and self.q is not None:
            self.question_tag(name, value)
            return

        # các tag cấu trúc -> kết thúc câu hỏi đang đọc
        self.finish_question()

        if name in ("EXAM_TITLE", "EXAM_TIME", "EXAM_DESC"):
            if self.part is not None:
                self.err(f"Tag {name} phải nằm ở đầu file, trước Part đầu tiên.")
            key = name.split("_")[1].lower()
            if self.exam[key] is not None:
                self.err(f"Tag {name} bị lặp.")
            if name == "EXAM_TIME":
                if not value.strip().isdigit() or int(value) <= 0:
                    self.err("EXAM_TIME phải là số phút > 0.")
                    return
                self.exam["time"] = int(value)
            else:
                self.exam[key] = value.strip()
        elif name == "PART":
            if self.group is not None:
                self.err(f"Nhóm '{self.group['title']}' chưa đóng bằng [{self.prefix}_GROUP_END].")
                self.finish_group()
            try:
                n = int(value.strip())
            except ValueError:
                n = None
            if n not in VALID_PARTS:
                self.err(f"Part '{value}' không hợp lệ (chỉ 5, 6, 7).")
                return
            if self.exam["parts"] and n <= self.exam["parts"][-1]["part"]:
                self.err(f"Part {n} sai thứ tự hoặc bị lặp.")
            self.part = {"part": n, "direction": "", "shuffle_q": None, "shuffle_a": None,
                         "questions": [], "groups": []}
            self.exam["parts"].append(self.part)
        elif name == "DIRECTION":
            if self.part is None:
                self.err("DIRECTION phải nằm sau PART.")
            else:
                self.part["direction"] = value.strip()
        elif name in ("SHUFFLE_Q", "SHUFFLE_A"):
            b = self.yes_no(value)
            if b is None:
                self.err(f"{name} phải là YES hoặc NO.")
                return
            if self.part is None:
                self.err(f"{name} phải nằm sau PART.")
            elif self.group is not None:
                if name == "SHUFFLE_A" or self.group["questions"] or self.group["passages"]:
                    self.err(f"{name} trong nhóm phải đặt ngay sau GROUP (chỉ SHUFFLE_Q).")
                else:
                    self.group["shuffle_q"] = b
            else:
                if self.part["questions"] or self.part["groups"]:
                    self.err(f"{name} của Part phải đặt trước câu hỏi/nhóm đầu tiên.")
                self.part["shuffle_" + name[-1].lower()] = b
        elif name == "GROUP":
            if self.part is None:
                self.err("GROUP phải nằm sau PART.")
                return
            if self.part["part"] == 5:
                self.err("Part 5 không dùng GROUP.")
            if self.group is not None:
                self.err(f"Nhóm '{self.group['title']}' chưa đóng trước khi mở nhóm mới.")
                self.finish_group()
            self.group = {"title": value.strip(), "shuffle_q": False,
                          "passages": [], "questions": []}
            self.part["groups"].append(self.group)
        elif name == "GROUP_END":
            if self.group is None:
                self.err("GROUP_END không có GROUP tương ứng.")
            else:
                if self.passage is not None:
                    self.err(f"Bài đọc chưa đóng bằng [{self.prefix}_PASSAGE_END].")
                    self.passage = None
                self.finish_group()
        elif name == "PASSAGE":
            if self.group is None:
                self.err("PASSAGE phải nằm trong GROUP.")
                return
            if self.group["questions"]:
                self.err("Bài đọc phải đặt trước các câu hỏi của nhóm.")
            self.passage = {"title": value.strip(), "html": [], "blanks": []}
            self.group["passages"].append(self.passage)
        elif name == "PASSAGE_END":
            if self.passage is None:
                self.err("PASSAGE_END không có PASSAGE tương ứng.")
            self.passage = None

    def parse(self, path):
        doc = Document(path)
        for block in iter_blocks(doc):
            self.line += 1
            if isinstance(block, Table):
                if self.passage is None:
                    self.err("Bảng chỉ được đặt bên trong bài đọc (PASSAGE).")
                else:
                    self.passage["html"].append(self.table_to_html(block))
                continue

            text = block.text
            if not text.strip():
                if next(block._p.iter(qn("a:blip")), None) is not None:
                    if self.passage is None:
                        self.err("Ảnh chỉ được đặt bên trong bài đọc (PASSAGE).")
                    else:
                        self.passage["html"].append(self.runs_to_html(block))
                continue
            self.check_prefixes(text)
            m = TAG_AT_START.match(text)

            # đang ở trong bài đọc: mọi thứ là nội dung, trừ PASSAGE_END
            if self.passage is not None:
                if m and m.group(2) == "PASSAGE_END":
                    self.handle_tag("PASSAGE_END", "")
                elif m and not BLANK_RE.match(m.group(2)):
                    self.err(f"Tag {m.group(2)} xuất hiện trong bài đọc "
                             f"(thiếu [{self.prefix}_PASSAGE_END]?).")
                    self.passage = None
                    self.handle_tag(m.group(2), m.group(3))
                else:
                    h = self.runs_to_html(block)
                    if h:
                        self.passage["html"].append(h)
                continue

            if m:
                if m.group(1) != self.prefix:
                    continue  # đã báo lỗi sai mã sinh viên
                self.handle_tag(m.group(2), m.group(3))
            elif self.q is not None and self.q_stage == "A":
                # dòng tiếp theo của nội dung câu hỏi
                self.q["text"] = (self.q["text"] + "\n" + text.strip()).strip()
            else:
                self.err(f"Nội dung không có tag: \"{text.strip()[:60]}\"")

        # ---- kết thúc file
        self.finish_question()
        if self.passage is not None:
            self.errors.append("Cuối file: bài đọc chưa đóng PASSAGE_END.")
        if self.group is not None:
            self.errors.append(f"Cuối file: nhóm '{self.group['title']}' chưa đóng GROUP_END.")
            self.finish_group()
        if not self.exam["title"]:
            self.errors.append(f"Thiếu tag [{self.prefix}_EXAM_TITLE].")
        if not self.exam["time"]:
            self.errors.append(f"Thiếu tag [{self.prefix}_EXAM_TIME].")
        if not self.exam["parts"]:
            self.errors.append("File không có Part nào.")
        if len(set(self.all_numbers)) != len(self.all_numbers):
            self.errors.append("Có số câu bị trùng.")
        for p in self.exam["parts"]:
            for g in p["groups"]:
                for ps in g["passages"]:
                    ps["html"] = "".join(ps["html"])
        return self.exam


def summary(exam):
    lines = [f"Đề: {exam['title']} | {exam['time']} phút"]
    total = 0
    for p in exam["parts"]:
        n = len(p["questions"]) + sum(len(g["questions"]) for g in p["groups"])
        total += n
        extra = f", {len(p['groups'])} nhóm" if p["groups"] else ""
        lines.append(f"  Part {p['part']}: {n} câu{extra} | hoán vị câu={p['shuffle_q']} "
                     f"| hoán vị đáp án={p['shuffle_a']}")
    lines.append(f"  Tổng: {total} câu")
    return "\n".join(lines)


def main():
    if len(sys.argv) < 3:
        sys.exit("Cách dùng: python kiem_tra_file_word.py <file.docx> <MSSV> [ket_qua.json]")
    path, prefix = sys.argv[1], sys.argv[2]
    parser = ExamParser(prefix)
    exam = parser.parse(path)
    if parser.errors:
        print(f"FILE SAI ĐỊNH DẠNG - {len(parser.errors)} lỗi, KHÔNG lưu dữ liệu:")
        for e in parser.errors:
            print("  -", e)
        sys.exit(1)
    print("FILE HỢP LỆ")
    print(summary(exam))
    if len(sys.argv) > 3:
        with open(sys.argv[3], "w", encoding="utf-8") as f:
            json.dump(exam, f, ensure_ascii=False, indent=2)
        print("Đã xuất JSON:", sys.argv[3])


if __name__ == "__main__":
    main()
