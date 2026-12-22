import { Check, Eye, Save } from "lucide-react"
import type { FormEvent } from "react"
import { useRef, useState } from "react"

import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import type { ExamPart, ExamPreview, ExamQuestion } from "@/services/exams"
import { examsApi } from "@/services/exams"

type SaveAction = (
  key: string,
  successMessage: string,
  action: () => Promise<unknown>,
) => void

interface ExamEditorProps {
  preview: ExamPreview
  busyKey: string | null
  onSave: SaveAction
  onPublish: () => void
  onClose: () => void
}

const fieldClass =
  "mt-1.5 w-full rounded-lg border border-slate-200 bg-white px-3 py-2.5 text-sm text-slate-900 outline-none transition focus:border-blue-800 focus:ring-2 focus:ring-blue-100"
const labelClass = "text-sm font-semibold text-slate-700"

function isChecked(value: boolean | number | null | undefined) {
  return value === true || value === 1
}

function ExamDetails({
  preview,
  busyKey,
  onSave,
}: Pick<ExamEditorProps, "preview" | "busyKey" | "onSave">) {
  const { exam } = preview

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const data = new FormData(event.currentTarget)
    onSave("exam-details", "Đã lưu thông tin đề thi.", () =>
      examsApi.updateExam(exam.Id, {
        title: String(data.get("title") ?? ""),
        description: String(data.get("description") ?? ""),
        duration_minutes: Number(data.get("duration_minutes")),
      }),
    )
  }

  return (
    <form
      className="grid gap-4 rounded-xl border border-slate-200 bg-white p-5 md:grid-cols-12"
      onSubmit={submit}
    >
      <fieldset className="contents" disabled={exam.Status === "closed"}>
        <label className={`${labelClass} md:col-span-6`} htmlFor="exam-title">
          Tên đề thi
          <Input
            className="mt-1.5"
            defaultValue={exam.Title}
            id="exam-title"
            name="title"
            required
          />
        </label>
        <label
          className={`${labelClass} md:col-span-3`}
          htmlFor="exam-duration"
        >
          Thời lượng (phút)
          <Input
            className="mt-1.5"
            defaultValue={exam.DurationMinutes}
            id="exam-duration"
            min={1}
            name="duration_minutes"
            required
            type="number"
          />
        </label>
        <div className={`${labelClass} md:col-span-3`}>
          <span>Tệp nguồn</span>
          <span className="mt-1.5 block truncate rounded-lg bg-slate-50 px-3 py-2.5 font-normal text-slate-600">
            {exam.SourceFileName}
          </span>
        </div>
        <label className={`${labelClass} md:col-span-10`}>
          Mô tả
          <textarea
            className={fieldClass}
            defaultValue={exam.Description ?? ""}
            name="description"
            rows={2}
          />
        </label>
        <div className="flex items-end md:col-span-2">
          <Button
            className="w-full bg-[#1e3a8a] hover:bg-[#172f70]"
            disabled={busyKey === "exam-details"}
            type="submit"
          >
            <Save aria-hidden="true" />
            Lưu thông tin
          </Button>
        </div>
      </fieldset>
    </form>
  )
}

function PartEditor({
  part,
  busyKey,
  onSave,
}: {
  part: ExamPart
  busyKey: string | null
  onSave: SaveAction
}) {
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const data = new FormData(event.currentTarget)
    onSave(`part-${part.Id}`, `Đã lưu hướng dẫn Part ${part.PartNumber}.`, () =>
      examsApi.updatePart(part.Id, {
        direction: String(data.get("direction") ?? ""),
        shuffle_questions: data.has("shuffle_questions"),
        shuffle_answers: data.has("shuffle_answers"),
      }),
    )
  }

  return (
    <form
      className="grid gap-4 rounded-xl border border-slate-200 bg-white p-5 lg:grid-cols-[1fr_auto]"
      onSubmit={submit}
    >
      <label className={labelClass}>
        Hướng dẫn Part {part.PartNumber}
        <textarea
          className={fieldClass}
          defaultValue={part.Direction}
          name="direction"
          rows={2}
        />
        <span className="mt-2 flex flex-wrap gap-4 font-normal text-slate-600">
          <span className="inline-flex items-center gap-2">
            <input
              defaultChecked={isChecked(part.ShuffleQuestions)}
              name="shuffle_questions"
              type="checkbox"
            />
            Hoán vị câu hỏi
          </span>
          <span className="inline-flex items-center gap-2">
            <input
              defaultChecked={isChecked(part.ShuffleAnswers)}
              name="shuffle_answers"
              type="checkbox"
            />
            Hoán vị đáp án mặc định
          </span>
        </span>
      </label>
      <div className="flex items-end">
        <Button
          className="w-full bg-[#1e3a8a] hover:bg-[#172f70] lg:w-auto"
          disabled={busyKey === `part-${part.Id}`}
          type="submit"
        >
          <Save aria-hidden="true" />
          Lưu hướng dẫn
        </Button>
      </div>
    </form>
  )
}

function PassageEditor({
  passage,
  busyKey,
  onSave,
}: {
  passage: ExamPart["groups"][number]["passages"][number]
  busyKey: string | null
  onSave: SaveAction
}) {
  const [html, setHtml] = useState(passage.ContentHtml)
  const editorFrame = useRef<HTMLIFrameElement>(null)
  const [editorDocument] = useState(
    () => `<!doctype html><html><head><meta charset="utf-8"><style>
      body{box-sizing:border-box;min-height:100%;margin:0;padding:16px;font:15px/1.65 Inter,Arial,sans-serif;color:#334155;outline:none}
      table{border-collapse:collapse;max-width:100%}td,th{border:1px solid #cbd5e1;padding:8px}
      img{max-width:100%;height:auto}.blank{color:#1e3a8a;font-weight:700}
      body:empty:before{color:#94a3b8;content:"Nhấp vào đây để chỉnh sửa bài đọc"}
    </style></head><body>${passage.ContentHtml}</body></html>`,
  )
  const previewHtml = `<!doctype html><html><head><meta charset="utf-8"><style>body{font:16px/1.65 Inter,Arial,sans-serif;color:#334155;padding:12px;margin:0}table{border-collapse:collapse;max-width:100%}td,th{border:1px solid #cbd5e1;padding:8px}img{max-width:100%;height:auto}.blank{color:#1e3a8a;font-weight:700}</style></head><body>${html}</body></html>`

  function handleEditorLoad() {
    const body = editorFrame.current?.contentDocument?.body
    if (!body) return
    body.contentEditable = "true"
    body.spellcheck = true
    body.addEventListener("input", () => setHtml(body.innerHTML))
  }

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const data = new FormData(event.currentTarget)
    onSave(`passage-${passage.Id}`, "Đã lưu bài đọc.", () =>
      examsApi.updatePassage(passage.Id, {
        title: String(data.get("title") ?? ""),
        content_html: html,
      }),
    )
  }

  return (
    <form
      className="mt-4 rounded-xl border border-slate-200 bg-slate-50 p-4"
      onSubmit={submit}
    >
      <div className="mb-3 flex items-center gap-2 text-sm font-bold text-slate-800">
        <Eye aria-hidden="true" className="size-4 text-blue-800" />
        Bài đọc · chỉnh sửa trực quan
      </div>
      <label className={labelClass} htmlFor={`passage-title-${passage.Id}`}>
        Tiêu đề bài đọc
        <Input
          className="mt-1.5 bg-white"
          defaultValue={passage.Title ?? ""}
          id={`passage-title-${passage.Id}`}
          name="title"
        />
      </label>
      <div className="mt-4 grid min-w-0 gap-4 xl:grid-cols-2">
        <div className="min-w-0">
          <span className={labelClass}>Chỉnh sửa nội dung</span>
          <p className="mt-1 text-xs font-normal leading-5 text-slate-500">
            Bấm vào khung để sửa trực tiếp. Bảng, ảnh và chỗ trống được giữ
            nguyên; nội dung sẽ được làm sạch khi lưu.
          </p>
          <iframe
            className="mt-2 h-[320px] w-full rounded-lg border border-slate-200 bg-white"
            onLoad={handleEditorLoad}
            ref={editorFrame}
            sandbox="allow-same-origin"
            srcDoc={editorDocument}
            title={`Chỉnh sửa ${passage.Title || "bài đọc"}`}
          />
        </div>
        <div className="min-w-0">
          <span className={labelClass}>Hiển thị cho thí sinh</span>
          <iframe
            className="mt-1.5 h-[265px] w-full rounded-lg border border-slate-200 bg-white"
            sandbox=""
            srcDoc={previewHtml}
            title={`Xem trước ${passage.Title || "bài đọc"}`}
          />
        </div>
      </div>
      <div className="mt-3 flex justify-end">
        <Button
          className="bg-[#1e3a8a] hover:bg-[#172f70]"
          disabled={busyKey === `passage-${passage.Id}`}
          type="submit"
        >
          <Save aria-hidden="true" />
          Lưu bài đọc
        </Button>
      </div>
    </form>
  )
}

function QuestionEditor({
  question,
  inheritedShuffle,
  busyKey,
  onSave,
}: {
  question: ExamQuestion
  inheritedShuffle: boolean
  busyKey: string | null
  onSave: SaveAction
}) {
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const data = new FormData(event.currentTarget)
    const shuffleValue = String(data.get("shuffle_a") ?? "inherit")
    onSave(
      `question-${question.Id}`,
      `Đã lưu câu ${question.QuestionNo}.`,
      () =>
        examsApi.updateQuestion(question.Id, {
          content: String(data.get("content") ?? ""),
          correct_label: String(data.get("correct_label") ?? ""),
          hint: String(data.get("hint") ?? ""),
          shuffle_a:
            shuffleValue === "inherit" ? null : shuffleValue === "true",
          options: {
            A: String(data.get("option_A") ?? ""),
            B: String(data.get("option_B") ?? ""),
            C: String(data.get("option_C") ?? ""),
            D: String(data.get("option_D") ?? ""),
          },
        }),
    )
  }

  return (
    <article className="rounded-xl border border-slate-200 bg-white p-4">
      <div className="flex min-w-0 flex-wrap items-start justify-between gap-3">
        <div className="flex min-w-0 items-start gap-3">
          <span className="grid size-8 shrink-0 place-items-center rounded-lg bg-blue-50 text-xs font-bold text-blue-900">
            {question.QuestionNo}
          </span>
          <p className="min-w-0 whitespace-pre-line text-sm font-semibold leading-6 text-slate-800">
            {question.Content || "Nội dung câu hỏi"}
          </p>
        </div>
        <span className="shrink-0 rounded-full bg-teal-50 px-2.5 py-1 text-xs font-bold text-teal-800">
          Đáp án {question.CorrectLabel}
        </span>
      </div>
      <div className="mt-3 grid min-w-0 gap-2 sm:grid-cols-2">
        {(["A", "B", "C", "D"] as const).map((label) => {
          const option = question.options.find((item) => item.Label === label)
          const isCorrect = question.CorrectLabel === label
          return (
            <p
              className={`min-w-0 rounded-lg px-3 py-2 text-sm leading-5 ${
                isCorrect
                  ? "bg-teal-50 text-teal-900 ring-1 ring-teal-200"
                  : "bg-slate-50 text-slate-600"
              }`}
              key={label}
            >
              <span className="mr-1.5 font-bold">{label}.</span>
              {option?.Content ?? "—"}
            </p>
          )
        })}
      </div>
      <details className="group mt-3 border-t border-slate-100 pt-3">
        <summary className="cursor-pointer list-none text-sm font-semibold text-blue-800 marker:hidden">
          <span className="group-open:hidden">Chỉnh sửa câu hỏi</span>
          <span className="hidden group-open:inline">Thu gọn trình sửa</span>
        </summary>
        <form className="pt-4" onSubmit={submit}>
          <label className={labelClass}>
            Nội dung câu hỏi
            <textarea
              className={fieldClass}
              defaultValue={question.Content}
              name="content"
              required
              rows={2}
            />
          </label>
          <div className="mt-4 grid gap-3 md:grid-cols-2">
            {(["A", "B", "C", "D"] as const).map((label) => {
              const option = question.options.find(
                (item) => item.Label === label,
              )
              return (
                <label
                  className={labelClass}
                  htmlFor={`question-${question.Id}-option-${label}`}
                  key={label}
                >
                  Đáp án {label}
                  <Input
                    className="mt-1.5"
                    defaultValue={option?.Content ?? ""}
                    id={`question-${question.Id}-option-${label}`}
                    name={`option_${label}`}
                    required
                  />
                </label>
              )
            })}
          </div>
          <div className="mt-4 grid gap-4 md:grid-cols-[180px_1fr]">
            <label className={labelClass}>
              Đáp án đúng
              <select
                className={fieldClass}
                defaultValue={question.CorrectLabel}
                name="correct_label"
              >
                {(["A", "B", "C", "D"] as const).map((label) => (
                  <option key={label} value={label}>
                    {label}
                  </option>
                ))}
              </select>
            </label>
            <label className={labelClass}>
              Gợi ý / giải thích
              <textarea
                className={fieldClass}
                defaultValue={question.Hint ?? ""}
                name="hint"
                rows={2}
              />
            </label>
          </div>
          <label className={`${labelClass} mt-4 block max-w-sm`}>
            Hoán vị đáp án
            <select
              className={fieldClass}
              defaultValue={
                question.ShuffleAnswers === null ||
                question.ShuffleAnswers === undefined
                  ? "inherit"
                  : isChecked(question.ShuffleAnswers)
                    ? "true"
                    : "false"
              }
              name="shuffle_a"
            >
              <option value="inherit">
                Theo mặc định Part ({inheritedShuffle ? "bật" : "tắt"})
              </option>
              <option value="true">Bật riêng cho câu này</option>
              <option value="false">Tắt riêng cho câu này</option>
            </select>
          </label>
          <div className="mt-4 flex justify-end">
            <Button
              className="bg-[#1e3a8a] hover:bg-[#172f70]"
              disabled={busyKey === `question-${question.Id}`}
              type="submit"
            >
              <Save aria-hidden="true" />
              Lưu câu hỏi
            </Button>
          </div>
        </form>
      </details>
    </article>
  )
}

function PartContent({
  part,
  busyKey,
  onSave,
}: {
  part: ExamPart
  busyKey: string | null
  onSave: SaveAction
}) {
  return (
    <section className="space-y-4">
      <div className="flex items-end justify-between gap-3">
        <div>
          <p className="text-xs font-bold uppercase tracking-[0.16em] text-teal-700">
            TOEIC Reading
          </p>
          <h3 className="mt-1 text-xl font-bold text-slate-900">
            Part {part.PartNumber}
          </h3>
        </div>
        <span className="text-sm text-slate-500">
          {part.questions.length +
            part.groups.reduce(
              (total, group) => total + group.questions.length,
              0,
            )}{" "}
          câu hỏi
        </span>
      </div>
      <PartEditor part={part} busyKey={busyKey} onSave={onSave} />
      {part.questions.length > 0 && (
        <div className="space-y-2">
          {part.questions.map((question) => (
            <QuestionEditor
              busyKey={busyKey}
              inheritedShuffle={isChecked(part.ShuffleAnswers)}
              key={question.Id}
              onSave={onSave}
              question={question}
            />
          ))}
        </div>
      )}
      {part.groups.map((group) => (
        <section
          className="rounded-2xl border border-slate-200 bg-white p-5"
          key={group.Id}
        >
          <form
            className="flex flex-col gap-3 sm:flex-row sm:items-end"
            onSubmit={(event) => {
              event.preventDefault()
              const data = new FormData(event.currentTarget)
              onSave(`group-${group.Id}`, "Đã lưu tiêu đề nhóm câu hỏi.", () =>
                examsApi.updateGroup(group.Id, {
                  title: String(data.get("title") ?? ""),
                  shuffle_questions: data.has("shuffle_questions"),
                }),
              )
            }}
          >
            <label
              className={`${labelClass} flex-1`}
              htmlFor={`group-title-${group.Id}`}
            >
              Nhóm câu hỏi / tiêu đề bài đọc
              <Input
                className="mt-1.5"
                defaultValue={group.Title}
                id={`group-title-${group.Id}`}
                name="title"
                required
              />
            </label>
            <label className="inline-flex items-center gap-2 pb-2 text-sm text-slate-600">
              <input
                defaultChecked={isChecked(group.ShuffleQuestions)}
                name="shuffle_questions"
                type="checkbox"
              />
              Hoán vị câu trong nhóm
            </label>
            <Button
              className="bg-[#1e3a8a] hover:bg-[#172f70]"
              disabled={busyKey === `group-${group.Id}`}
              type="submit"
            >
              <Save aria-hidden="true" />
              Lưu nhóm
            </Button>
          </form>
          {group.passages.map((passage) => (
            <PassageEditor
              busyKey={busyKey}
              key={passage.Id}
              onSave={onSave}
              passage={passage}
            />
          ))}
          {group.questions.length > 0 && (
            <div className="mt-4 space-y-2">
              {group.questions.map((question) => (
                <QuestionEditor
                  busyKey={busyKey}
                  inheritedShuffle={isChecked(part.ShuffleAnswers)}
                  key={question.Id}
                  onSave={onSave}
                  question={question}
                />
              ))}
            </div>
          )}
        </section>
      ))}
    </section>
  )
}

export function ExamEditor({
  preview,
  busyKey,
  onSave,
  onPublish,
  onClose,
}: ExamEditorProps) {
  const [activePartId, setActivePartId] = useState(preview.parts[0]?.Id ?? null)
  const questionCount = preview.parts.reduce(
    (total, part) =>
      total +
      part.questions.length +
      part.groups.reduce(
        (groupTotal, group) => groupTotal + group.questions.length,
        0,
      ),
    0,
  )
  const activePart =
    preview.parts.find((part) => part.Id === activePartId) ?? preview.parts[0]

  return (
    <div className="min-w-0 w-full space-y-6">
      <div className="flex min-w-0 flex-col gap-4 border-b border-slate-200 pb-5 lg:flex-row lg:items-start lg:justify-between">
        <div className="min-w-0">
          <p className="text-xs font-bold uppercase tracking-[0.18em] text-teal-700">
            Rà soát đề thi
          </p>
          <h2 className="mt-1 break-words text-2xl font-bold tracking-tight text-slate-950">
            {preview.exam.Title}
          </h2>
          <p className="mt-2 text-sm text-slate-500">
            {questionCount} câu hỏi <span className="px-1">·</span>{" "}
            {preview.exam.DurationMinutes} phút <span className="px-1">·</span>{" "}
            {preview.parts.length} phần
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          {preview.exam.Status === "draft" && (
            <Button
              className="bg-teal-700 text-white hover:bg-teal-800"
              onClick={onPublish}
              type="button"
            >
              <Check aria-hidden="true" />
              Xuất bản đề
            </Button>
          )}
          {preview.exam.Status === "published" && (
            <Button onClick={onClose} type="button" variant="outline">
              Đóng ca thi
            </Button>
          )}
        </div>
      </div>
      {preview.exam.Status === "closed" && (
        <p className="rounded-xl border border-slate-200 bg-slate-100 px-4 py-3 text-sm text-slate-600">
          Đề đã đóng. Nội dung chỉ xem được và không thể chỉnh sửa.
        </p>
      )}
      <ExamDetails busyKey={busyKey} onSave={onSave} preview={preview} />
      {activePart ? (
        <fieldset
          className="min-w-0"
          disabled={preview.exam.Status === "closed"}
        >
          <Tabs
            onValueChange={(value) => {
              const nextPart = preview.parts.find(
                (part) => String(part.PartNumber) === value,
              )
              if (nextPart) setActivePartId(nextPart.Id)
            }}
            value={String(activePart.PartNumber)}
          >
            <TabsList className="mb-5 flex h-auto w-full justify-start gap-1 overflow-x-auto rounded-xl bg-slate-100 p-1">
              {preview.parts.map((part) => (
                <TabsTrigger
                  className="min-w-24 flex-1 rounded-lg px-4 py-2.5 text-sm data-[state=active]:bg-white data-[state=active]:text-blue-900 data-[state=active]:shadow-sm"
                  key={part.Id}
                  value={String(part.PartNumber)}
                >
                  Part {part.PartNumber}
                </TabsTrigger>
              ))}
            </TabsList>
            {preview.parts.map((part) => (
              <TabsContent
                className="mt-0 min-w-0 focus-visible:outline-none data-[state=inactive]:hidden"
                forceMount
                key={part.Id}
                value={String(part.PartNumber)}
              >
                <div className="grid min-w-0 gap-5 xl:grid-cols-[minmax(0,1.65fr)_minmax(250px,0.75fr)]">
                  <div className="min-w-0">
                    <PartContent
                      busyKey={busyKey}
                      key={part.Id}
                      onSave={onSave}
                      part={part}
                    />
                  </div>
                  <PartSummary
                    examStatus={preview.exam.Status}
                    part={part}
                    questionCount={
                      part.questions.length +
                      part.groups.reduce(
                        (total, group) => total + group.questions.length,
                        0,
                      )
                    }
                  />
                </div>
              </TabsContent>
            ))}
          </Tabs>
        </fieldset>
      ) : (
        <p className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">
          Đề thi chưa có Part để rà soát.
        </p>
      )}
    </div>
  )
}

function PartSummary({
  examStatus,
  part,
  questionCount,
}: {
  examStatus: ExamPreview["exam"]["Status"]
  part: ExamPart
  questionCount: number
}) {
  const questions = [
    ...part.questions,
    ...part.groups.flatMap((group) => group.questions),
  ]
  const missingCorrectAnswer = questions.filter(
    (question) =>
      !["A", "B", "C", "D"].includes(question.CorrectLabel) ||
      question.options.length !== 4,
  ).length

  return (
    <aside className="min-w-0 self-start rounded-2xl border border-slate-200 bg-white p-5 shadow-sm xl:sticky xl:top-24">
      <h3 className="font-bold text-slate-900">Tóm tắt và kiểm tra</h3>
      <p className="mt-1 text-sm text-slate-500">Part {part.PartNumber}</p>
      <div className="mt-5 grid grid-cols-2 gap-3">
        <div className="rounded-xl bg-slate-50 p-3">
          <p className="text-xs text-slate-500">Số câu</p>
          <p className="mt-1 text-xl font-bold tabular-nums text-slate-900">
            {questionCount}
          </p>
        </div>
        <div className="rounded-xl bg-slate-50 p-3">
          <p className="text-xs text-slate-500">Nhóm đọc</p>
          <p className="mt-1 text-xl font-bold tabular-nums text-slate-900">
            {part.groups.length}
          </p>
        </div>
      </div>
      <ul className="mt-5 space-y-3 text-sm">
        <li className="flex items-start gap-2">
          <span
            className={`mt-0.5 size-2 shrink-0 rounded-full ${
              missingCorrectAnswer === 0 ? "bg-emerald-500" : "bg-red-500"
            }`}
          />
          <span className="text-slate-600">
            {missingCorrectAnswer === 0
              ? "Câu hỏi có đáp án hợp lệ"
              : `${missingCorrectAnswer} câu cần kiểm tra đáp án`}
          </span>
        </li>
        <li className="flex items-start gap-2">
          <span
            className={`mt-0.5 size-2 shrink-0 rounded-full ${
              examStatus === "closed" ? "bg-slate-400" : "bg-emerald-500"
            }`}
          />
          <span className="text-slate-600">
            {examStatus === "closed"
              ? "Đề đã đóng, chỉ xem"
              : "Bấm nút Lưu để cập nhật nội dung"}
          </span>
        </li>
        <li className="flex items-start gap-2">
          <span className="mt-0.5 size-2 shrink-0 rounded-full bg-blue-500" />
          <span className="text-slate-600">
            Hướng dẫn và cài đặt hoán vị ở đầu Part
          </span>
        </li>
      </ul>
    </aside>
  )
}
