import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query"
import { Link } from "@tanstack/react-router"
import type { LucideIcon } from "lucide-react"
import {
  AlertCircle,
  BarChart3,
  BookOpen,
  Check,
  Clock3,
  Eye,
  FileUp,
  LoaderCircle,
  Search,
  UploadCloud,
  X,
} from "lucide-react"
import type { FormEvent } from "react"
import { useMemo, useRef, useState } from "react"
import { toast } from "sonner"

import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import {
  ExamApiError,
  type ExamListItem,
  type ExamStatus,
  examsApi,
} from "@/services/exams"

type ExamManagementProps = {
  mode: "dashboard" | "list"
}

const statuses: Array<{ value: "all" | ExamStatus; label: string }> = [
  { value: "all", label: "Tất cả" },
  { value: "draft", label: "Bản nháp" },
  { value: "published", label: "Đã xuất bản" },
  { value: "closed", label: "Đã đóng" },
]

const statusNames: Record<ExamStatus, string> = {
  draft: "Bản nháp",
  published: "Đã xuất bản",
  closed: "Đã đóng",
}

function formatDate(value: string) {
  const date = new Date(value)
  return Number.isNaN(date.getTime())
    ? "—"
    : new Intl.DateTimeFormat("vi-VN", {
        day: "2-digit",
        month: "2-digit",
        year: "numeric",
      }).format(date)
}

function statusStyle(status: ExamStatus) {
  if (status === "published") return "bg-emerald-50 text-emerald-800"
  if (status === "closed") return "bg-slate-100 text-slate-600"
  return "bg-amber-50 text-amber-800"
}

export function ExamManagement({ mode }: ExamManagementProps) {
  const queryClient = useQueryClient()
  const fileInput = useRef<HTMLInputElement>(null)
  const [file, setFile] = useState<File | null>(null)
  const [uploadErrors, setUploadErrors] = useState<string[]>([])
  const [search, setSearch] = useState("")
  const [statusFilter, setStatusFilter] = useState<"all" | ExamStatus>("all")

  const examsQuery = useQuery({
    queryKey: ["exams"],
    queryFn: examsApi.list,
  })

  const uploadMutation = useMutation({
    mutationFn: (selectedFile: File) => examsApi.upload(selectedFile),
    onSuccess: async () => {
      setUploadErrors([])
      setFile(null)
      if (fileInput.current) fileInput.current.value = ""
      await queryClient.invalidateQueries({ queryKey: ["exams"] })
      toast.success(
        "Tải đề thi lên thành công. Hãy rà soát trước khi xuất bản.",
      )
    },
    onError: (error) => {
      setUploadErrors(
        error instanceof ExamApiError ? error.messages : [error.message],
      )
    },
  })

  const filteredExams = useMemo(() => {
    const exams = examsQuery.data ?? []
    const normalizedSearch = search.trim().toLocaleLowerCase("vi")
    return exams.filter((exam) => {
      const matchesSearch =
        !normalizedSearch ||
        exam.Title.toLocaleLowerCase("vi").includes(normalizedSearch) ||
        (exam.Description ?? "")
          .toLocaleLowerCase("vi")
          .includes(normalizedSearch)
      return (
        matchesSearch &&
        (statusFilter === "all" || exam.Status === statusFilter)
      )
    })
  }, [examsQuery.data, search, statusFilter])

  const exams = examsQuery.data ?? []
  const publishedCount = exams.filter(
    (exam) => exam.Status === "published",
  ).length
  const draftCount = exams.filter((exam) => exam.Status === "draft").length
  const totalQuestionCount = exams.reduce(
    (total, exam) => total + exam.QuestionCount,
    0,
  )

  async function performAction(
    successMessage: string,
    action: () => Promise<unknown>,
  ) {
    try {
      await action()
      await queryClient.invalidateQueries({ queryKey: ["exams"] })
      await queryClient.invalidateQueries({ queryKey: ["exam-statistics"] })
      toast.success(successMessage)
    } catch (error) {
      const message =
        error instanceof Error ? error.message : "Không thể hoàn tất thao tác."
      toast.error(message)
    }
  }

  function publishExam(examId: number) {
    void performAction("Đề thi đã được xuất bản.", () =>
      examsApi.publish(examId),
    )
  }

  function closeExam(examId: number) {
    if (
      !window.confirm(
        "Đóng đề thi này? Sau khi đóng, không thể chỉnh sửa hoặc xuất bản lại.",
      )
    ) {
      return
    }
    void performAction("Đã đóng ca thi.", () => examsApi.close(examId))
  }

  function submitUpload(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setUploadErrors([])
    if (!file) {
      setUploadErrors(["Vui lòng chọn tệp .docx cần tải lên."])
      return
    }
    uploadMutation.mutate(file)
  }

  return (
    <div className="min-w-0 w-full space-y-7 pb-10">
      {mode === "dashboard" ? (
        <>
          <header className="flex flex-col gap-2">
            <p className="text-xs font-bold uppercase tracking-[0.18em] text-teal-700">
              Cổng giảng viên
            </p>
            <h1 className="text-3xl font-bold tracking-tight text-slate-950">
              Tổng quan
            </h1>
            <p className="max-w-2xl text-sm leading-6 text-slate-500">
              Quản lý đề thi TOEIC Reading, rà soát nội dung và theo dõi kết quả
              của sinh viên.
            </p>
          </header>

          <section
            aria-label="Tổng quan đề thi"
            className="grid min-w-0 gap-4 sm:grid-cols-2 xl:grid-cols-4"
          >
            <MetricCard
              icon={BookOpen}
              label="Tổng số đề"
              value={exams.length}
            />
            <MetricCard
              icon={Check}
              label="Đã xuất bản"
              value={publishedCount}
              tone="teal"
            />
            <MetricCard
              icon={Clock3}
              label="Bản nháp"
              value={draftCount}
              tone="amber"
            />
            <MetricCard
              icon={FileUp}
              label="Tổng câu hỏi"
              value={totalQuestionCount}
              tone="slate"
            />
          </section>

          <UploadCard
            errors={uploadErrors}
            file={file}
            fileInput={fileInput}
            isPending={uploadMutation.isPending}
            onFileChange={(selectedFile) => {
              setFile(selectedFile)
              setUploadErrors([])
            }}
            onSubmit={submitUpload}
          />
        </>
      ) : (
        <header className="flex flex-col gap-2">
          <p className="text-xs font-bold uppercase tracking-[0.18em] text-teal-700">
            Kho đề thi
          </p>
          <h1 className="text-3xl font-bold tracking-tight text-slate-950">
            Đề thi
          </h1>
          <p className="text-sm leading-6 text-slate-500">
            Tìm kiếm, rà soát, xuất bản hoặc đóng ca thi.
          </p>
        </header>
      )}

      <section className="min-w-0 rounded-2xl border border-slate-200 bg-white shadow-sm">
        <div className="flex min-w-0 flex-col gap-4 border-b border-slate-200 p-5 md:px-6">
          <div className="flex flex-col justify-between gap-3 sm:flex-row sm:items-end">
            <div>
              <p className="text-xs font-bold uppercase tracking-[0.16em] text-teal-700">
                Danh sách
              </p>
              <h2 className="mt-1 text-xl font-bold text-slate-900">
                {mode === "dashboard" ? "Đề thi gần đây" : "Tất cả đề thi"}
              </h2>
            </div>
            <label
              className="relative w-full sm:max-w-xs"
              htmlFor="exam-search"
            >
              <Search
                aria-hidden="true"
                className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400"
              />
              <Input
                aria-label="Tìm đề thi"
                className="w-full pl-9"
                id="exam-search"
                onChange={(event) => setSearch(event.target.value)}
                placeholder="Tìm tên đề..."
                value={search}
              />
            </label>
          </div>
          <fieldset className="flex min-w-0 flex-wrap gap-2 border-0 p-0">
            <legend className="sr-only">Lọc trạng thái</legend>
            {statuses.map((status) => (
              <button
                aria-pressed={statusFilter === status.value}
                className={`rounded-full border px-3 py-1.5 text-xs font-semibold transition ${
                  statusFilter === status.value
                    ? "border-blue-900 bg-blue-900 text-white"
                    : "border-slate-200 bg-white text-slate-600 hover:border-blue-300 hover:text-blue-900"
                }`}
                key={status.value}
                onClick={() => setStatusFilter(status.value)}
                type="button"
              >
                {status.label}
              </button>
            ))}
          </fieldset>
        </div>

        {examsQuery.isPending ? (
          <LoadingState message="Đang tải danh sách đề..." />
        ) : examsQuery.isError ? (
          <ErrorState
            message={examsQuery.error.message}
            onRetry={() => void examsQuery.refetch()}
          />
        ) : filteredExams.length === 0 ? (
          <div className="px-6 py-14 text-center">
            <span className="mx-auto grid size-12 place-items-center rounded-2xl bg-slate-100 text-slate-500">
              <BookOpen aria-hidden="true" className="size-5" />
            </span>
            <h3 className="mt-4 font-bold text-slate-800">
              {exams.length ? "Không tìm thấy đề phù hợp" : "Chưa có đề thi"}
            </h3>
            <p className="mt-1 text-sm text-slate-500">
              {exams.length
                ? "Thử đổi từ khóa hoặc bộ lọc trạng thái."
                : mode === "dashboard"
                  ? "Tải tệp DOCX lên để bắt đầu tạo đề thi."
                  : "Tạo đề từ trang Tổng quan."}
            </p>
          </div>
        ) : (
          <div className="max-w-full overflow-x-auto">
            <table className="w-full min-w-[850px] table-fixed text-left text-sm">
              <colgroup>
                <col className="w-[30%]" />
                <col className="w-[10%]" />
                <col className="w-[12%]" />
                <col className="w-[13%]" />
                <col className="w-[12%]" />
                <col className="w-[23%]" />
              </colgroup>
              <thead className="bg-slate-50 text-[11px] font-bold uppercase tracking-wide text-slate-500">
                <tr>
                  <th className="px-4 py-3.5 md:px-5">Tên đề thi</th>
                  <th className="px-3 py-3.5">Số câu</th>
                  <th className="px-3 py-3.5">Thời lượng</th>
                  <th className="px-3 py-3.5">Trạng thái</th>
                  <th className="px-3 py-3.5">Ngày tạo</th>
                  <th className="px-3 py-3.5 text-right">Thao tác</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {filteredExams.map((exam) => (
                  <ExamTableRow
                    exam={exam}
                    key={exam.Id}
                    onClose={() => closeExam(exam.Id)}
                    onPublish={() => publishExam(exam.Id)}
                  />
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  )
}

function MetricCard({
  icon: Icon,
  label,
  value,
  tone = "blue",
}: {
  icon: LucideIcon
  label: string
  value: number
  tone?: "blue" | "teal" | "amber" | "slate"
}) {
  const toneClasses = {
    blue: "bg-blue-50 text-blue-900",
    teal: "bg-teal-50 text-teal-800",
    amber: "bg-amber-50 text-amber-800",
    slate: "bg-slate-100 text-slate-700",
  }

  return (
    <div className="flex min-w-0 items-center gap-4 rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
      <span
        className={`grid size-11 shrink-0 place-items-center rounded-xl ${toneClasses[tone]}`}
      >
        <Icon aria-hidden="true" className="size-5" />
      </span>
      <div className="min-w-0">
        <p className="text-sm text-slate-500">{label}</p>
        <p className="mt-1 text-2xl font-bold tabular-nums text-slate-950">
          {value.toLocaleString("vi-VN")}
        </p>
      </div>
    </div>
  )
}

function UploadCard({
  errors,
  file,
  fileInput,
  isPending,
  onFileChange,
  onSubmit,
}: {
  errors: string[]
  file: File | null
  fileInput: React.RefObject<HTMLInputElement | null>
  isPending: boolean
  onFileChange: (file: File | null) => void
  onSubmit: (event: FormEvent<HTMLFormElement>) => void
}) {
  return (
    <section className="min-w-0 rounded-2xl border border-slate-200 bg-white p-5 shadow-sm md:p-6">
      <div className="flex items-start gap-3">
        <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-blue-50 text-blue-900">
          <UploadCloud aria-hidden="true" className="size-5" />
        </span>
        <div className="min-w-0">
          <h2 className="text-lg font-bold text-slate-900">
            Tải đề thi từ Word
          </h2>
          <p className="mt-1 text-sm leading-5 text-slate-500">
            Chọn tệp .docx có tag TOEIC. Hệ thống sẽ kiểm tra cấu trúc và hiển
            thị đầy đủ lỗi nếu tệp không hợp lệ.
          </p>
        </div>
      </div>

      <form className="mt-5" onSubmit={onSubmit}>
        <label
          className="flex min-h-24 cursor-pointer flex-col items-center justify-center rounded-xl border border-dashed border-slate-300 bg-slate-50 px-4 py-4 text-center transition hover:border-blue-400 hover:bg-blue-50/40"
          htmlFor="exam-docx"
        >
          <FileUp aria-hidden="true" className="mb-2 size-5 text-blue-800" />
          <span className="max-w-full truncate text-sm font-semibold text-slate-800">
            {file ? file.name : "Chọn tệp DOCX để tải lên"}
          </span>
          <span className="mt-1 text-xs text-slate-500">
            Chỉ chấp nhận Microsoft Word (.docx)
          </span>
          <input
            accept=".docx,application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            className="sr-only"
            id="exam-docx"
            onChange={(event) => onFileChange(event.target.files?.[0] ?? null)}
            ref={fileInput}
            type="file"
          />
        </label>
        <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
          <p className="text-xs text-slate-500">
            Đề mới sẽ ở trạng thái bản nháp cho đến khi được xuất bản.
          </p>
          <Button
            className="bg-[#1e3a8a] hover:bg-[#172f70]"
            disabled={isPending || !file}
            type="submit"
          >
            {isPending ? (
              <LoaderCircle aria-hidden="true" className="animate-spin" />
            ) : (
              <UploadCloud aria-hidden="true" />
            )}
            {isPending ? "Đang kiểm tra..." : "Tải đề lên"}
          </Button>
        </div>
      </form>

      {errors.length > 0 && (
        <div
          className="mt-4 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-900"
          role="alert"
        >
          <div className="flex items-start gap-2 font-bold">
            <AlertCircle
              aria-hidden="true"
              className="mt-0.5 size-4 shrink-0"
            />
            Không thể tải đề lên. Hãy sửa các lỗi sau:
          </div>
          <ul className="mt-2 list-inside list-disc space-y-1">
            {errors.map((error, index) => (
              <li key={`${index}-${error}`}>{error}</li>
            ))}
          </ul>
        </div>
      )}
    </section>
  )
}

function ExamTableRow({
  exam,
  onClose,
  onPublish,
}: {
  exam: ExamListItem
  onClose: () => void
  onPublish: () => void
}) {
  return (
    <tr className="align-middle transition hover:bg-slate-50">
      <td className="px-4 py-4 md:px-5">
        <Link
          className="block truncate font-semibold text-slate-900 hover:text-blue-800"
          params={{ examId: String(exam.Id) }}
          to="/exams/$examId"
        >
          {exam.Title}
        </Link>
        <p className="mt-1 truncate text-xs text-slate-500">
          {exam.Description || "Chưa có mô tả"}
        </p>
      </td>
      <td className="px-3 py-4 tabular-nums text-slate-700">
        {exam.QuestionCount}
      </td>
      <td className="px-3 py-4 tabular-nums text-slate-700">
        {exam.DurationMinutes} phút
      </td>
      <td className="px-3 py-4">
        <span
          className={`inline-flex rounded-full px-2.5 py-1 text-[11px] font-bold ${statusStyle(
            exam.Status,
          )}`}
        >
          {statusNames[exam.Status]}
        </span>
      </td>
      <td className="px-3 py-4 text-xs tabular-nums text-slate-500">
        {formatDate(exam.CreatedAt)}
      </td>
      <td className="px-3 py-4">
        <div className="flex items-center justify-end gap-1.5">
          <Button asChild size="sm" variant="outline">
            <Link
              aria-label={`Rà soát ${exam.Title}`}
              params={{ examId: String(exam.Id) }}
              to="/exams/$examId"
            >
              <Eye aria-hidden="true" />
              <span className="hidden xl:inline">Rà soát</span>
            </Link>
          </Button>
          <Button
            asChild
            aria-label={`Thống kê ${exam.Title}`}
            size="icon"
            variant="ghost"
          >
            <Link search={{ examId: exam.Id }} to="/statistics">
              <BarChart3 aria-hidden="true" />
            </Link>
          </Button>
          {exam.Status === "draft" && (
            <Button
              aria-label={`Xuất bản ${exam.Title}`}
              className="text-teal-800 hover:bg-teal-50 hover:text-teal-900"
              onClick={onPublish}
              size="icon"
              variant="ghost"
            >
              <Check aria-hidden="true" />
            </Button>
          )}
          {exam.Status === "published" && (
            <Button
              aria-label={`Đóng ca thi ${exam.Title}`}
              className="text-slate-600 hover:bg-slate-100"
              onClick={onClose}
              size="icon"
              variant="ghost"
            >
              <X aria-hidden="true" />
            </Button>
          )}
        </div>
      </td>
    </tr>
  )
}

function LoadingState({ message }: { message: string }) {
  return (
    <div className="flex items-center justify-center gap-2 p-12 text-sm text-slate-500">
      <LoaderCircle aria-hidden="true" className="size-4 animate-spin" />
      {message}
    </div>
  )
}

function ErrorState({
  message,
  onRetry,
}: {
  message: string
  onRetry: () => void
}) {
  return (
    <div className="m-5 flex items-start gap-3 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
      <AlertCircle aria-hidden="true" className="mt-0.5 size-4 shrink-0" />
      <div>
        <p className="font-bold">Không tải được danh sách đề thi.</p>
        <p className="mt-1">{message}</p>
        <Button className="mt-3" onClick={onRetry} size="sm" variant="outline">
          Thử lại
        </Button>
      </div>
    </div>
  )
}
