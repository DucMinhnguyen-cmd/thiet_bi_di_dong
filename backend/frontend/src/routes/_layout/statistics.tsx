import { useQueries, useQuery } from "@tanstack/react-query"
import { createFileRoute } from "@tanstack/react-router"
import { AlertCircle, BarChart3, LoaderCircle } from "lucide-react"
import { useMemo } from "react"

import { Button } from "@/components/ui/button"
import {
  type ExamListItem,
  type ExamStatistics,
  examsApi,
} from "@/services/exams"

export const Route = createFileRoute("/_layout/statistics")({
  component: StatisticsPage,
  validateSearch: (search: Record<string, unknown>): { examId?: number } => {
    const examId = Number(search.examId)
    return Number.isSafeInteger(examId) && examId > 0 ? { examId } : {}
  },
  head: () => ({
    meta: [{ title: "Thống kê - TOEIC Reading" }],
  }),
})

function StatisticsPage() {
  const selectedExamId = Route.useSearch().examId ?? "all"
  const navigate = Route.useNavigate()
  const examsQuery = useQuery({
    queryKey: ["exams"],
    queryFn: examsApi.list,
  })
  const exams = examsQuery.data ?? []
  const statisticsQueries = useQueries({
    queries: exams.map((exam) => ({
      queryKey: ["exam-statistics", exam.Id],
      queryFn: () => examsApi.statistics(exam.Id),
    })),
  })

  const rows = useMemo(
    () =>
      exams.map((exam, index) => ({
        exam,
        statistics: statisticsQueries[index]?.data,
        isPending: statisticsQueries[index]?.isPending ?? false,
        error: statisticsQueries[index]?.error,
      })),
    [exams, statisticsQueries],
  )
  const selectedRow =
    selectedExamId === "all"
      ? undefined
      : rows.find((row) => row.exam.Id === selectedExamId)

  const totalAttempts = rows.reduce(
    (total, row) => total + (row.statistics?.attempt_count ?? 0),
    0,
  )
  const overallAverageCorrect =
    totalAttempts === 0
      ? 0
      : rows.reduce(
          (total, row) =>
            total +
            (row.statistics?.average_correct ?? 0) *
              (row.statistics?.attempt_count ?? 0),
          0,
        ) / totalAttempts
  const publishedCount = exams.filter(
    (exam) => exam.Status === "published",
  ).length
  const isLoading = examsQuery.isPending || rows.some((row) => row.isPending)
  const errorRow = rows.find((row) => row.error)

  return (
    <div className="min-w-0 w-full space-y-7 pb-10">
      <header className="flex min-w-0 flex-col gap-4 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <p className="text-xs font-bold uppercase tracking-[0.18em] text-teal-700">
            Báo cáo kết quả
          </p>
          <h1 className="mt-1 text-3xl font-bold tracking-tight text-slate-950">
            Thống kê
          </h1>
          <p className="mt-2 max-w-2xl text-sm leading-6 text-slate-500">
            Tổng hợp lượt thi và số câu đúng từ các lượt đã nộp.
          </p>
        </div>
        <label className="w-full sm:max-w-xs">
          <span className="mb-1.5 block text-xs font-semibold text-slate-600">
            Lọc theo đề thi
          </span>
          <select
            className="h-10 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm text-slate-800 outline-none focus:border-blue-800 focus:ring-2 focus:ring-blue-100"
            onChange={(event) =>
              void navigate({
                search:
                  event.target.value === "all"
                    ? {}
                    : { examId: Number(event.target.value) },
              })
            }
            value={selectedExamId}
          >
            <option value="all">Tất cả đề thi</option>
            {exams.map((exam) => (
              <option key={exam.Id} value={exam.Id}>
                {exam.Title}
              </option>
            ))}
          </select>
        </label>
      </header>

      {examsQuery.isError && (
        <StatisticsError
          message={examsQuery.error.message}
          onRetry={() => void examsQuery.refetch()}
        />
      )}
      {!examsQuery.isError && errorRow && (
        <StatisticsError
          message={`Không tải được thống kê đề “${errorRow.exam.Title}”: ${String(
            errorRow.error,
          )}`}
          onRetry={() => {
            const index = rows.indexOf(errorRow)
            void statisticsQueries[index]?.refetch()
          }}
        />
      )}

      {isLoading ? (
        <div className="flex items-center justify-center gap-2 rounded-2xl border border-slate-200 bg-white py-16 text-sm text-slate-500">
          <LoaderCircle aria-hidden="true" className="size-4 animate-spin" />
          Đang tải số liệu...
        </div>
      ) : !examsQuery.isError && !errorRow ? (
        <>
          <section
            aria-label="Chỉ số thống kê"
            className="grid min-w-0 gap-4 sm:grid-cols-2 xl:grid-cols-4"
          >
            <MetricCard
              label="Số đề thi"
              value={exams.length.toLocaleString("vi-VN")}
            />
            <MetricCard
              label="Lượt thi đã nộp"
              value={(
                selectedRow?.statistics?.attempt_count ?? totalAttempts
              ).toLocaleString("vi-VN")}
            />
            <MetricCard
              label="Số câu đúng trung bình"
              value={(
                selectedRow?.statistics?.average_correct ??
                overallAverageCorrect
              ).toFixed(1)}
            />
            <MetricCard
              label="Đề đã xuất bản"
              value={publishedCount.toLocaleString("vi-VN")}
            />
          </section>

          <div className="grid min-w-0 gap-5 xl:grid-cols-[minmax(0,1.1fr)_minmax(0,0.9fr)]">
            <section className="min-w-0 rounded-2xl border border-slate-200 bg-white p-5 shadow-sm md:p-6">
              <div className="flex items-center gap-3">
                <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-blue-50 text-blue-900">
                  <BarChart3 aria-hidden="true" className="size-5" />
                </span>
                <div>
                  <h2 className="font-bold text-slate-900">Lượt thi theo đề</h2>
                  <p className="mt-0.5 text-xs text-slate-500">
                    Số lượt đã nộp, không tính lượt đang làm.
                  </p>
                </div>
              </div>
              {rows.length === 0 ? (
                <p className="mt-6 rounded-xl bg-slate-50 p-4 text-sm text-slate-500">
                  Chưa có đề thi để thống kê.
                </p>
              ) : (
                <div className="mt-6 space-y-5">
                  {rows.map((row) => {
                    const count = row.statistics?.attempt_count ?? 0
                    const maxCount = Math.max(
                      1,
                      ...rows.map(
                        (candidate) => candidate.statistics?.attempt_count ?? 0,
                      ),
                    )
                    return (
                      <div className="min-w-0" key={row.exam.Id}>
                        <div className="mb-2 flex min-w-0 items-center justify-between gap-3 text-sm">
                          <span className="truncate font-medium text-slate-700">
                            {row.exam.Title}
                          </span>
                          <span className="shrink-0 font-semibold tabular-nums text-slate-900">
                            {count}
                          </span>
                        </div>
                        <div className="h-2 overflow-hidden rounded-full bg-slate-100">
                          <div
                            className="h-full rounded-full bg-teal-600 transition-all"
                            style={{ width: `${(count / maxCount) * 100}%` }}
                          />
                        </div>
                      </div>
                    )
                  })}
                </div>
              )}
            </section>

            <section className="min-w-0 rounded-2xl border border-slate-200 bg-white p-5 shadow-sm md:p-6">
              <h2 className="font-bold text-slate-900">
                10 câu sai nhiều nhất
              </h2>
              <p className="mt-1 text-xs leading-5 text-slate-500">
                {selectedRow
                  ? `Thống kê riêng cho đề “${selectedRow.exam.Title}”.`
                  : "Chọn một đề ở bộ lọc để xem chính xác các câu sai nhiều nhất."}
              </p>
              {!selectedRow ? (
                <div className="mt-5 rounded-xl border border-dashed border-slate-200 bg-slate-50 p-5 text-sm text-slate-500">
                  API hiện cung cấp top câu sai theo từng đề, vì vậy hãy chọn đề
                  cần xem để tránh gộp nhầm số câu giữa các đề.
                </div>
              ) : (
                <WrongQuestions
                  exam={selectedRow.exam}
                  statistics={selectedRow.statistics}
                />
              )}
            </section>
          </div>
        </>
      ) : null}
    </div>
  )
}

function MetricCard({ label, value }: { label: string; value: string }) {
  return (
    <div className="min-w-0 rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
      <p className="text-sm text-slate-500">{label}</p>
      <p className="mt-2 truncate text-2xl font-bold tabular-nums text-slate-950">
        {value}
      </p>
    </div>
  )
}

function WrongQuestions({
  exam,
  statistics,
}: {
  exam: ExamListItem
  statistics: ExamStatistics | undefined
}) {
  if (!statistics) return null
  if (statistics.top_wrong.length === 0) {
    return (
      <p className="mt-5 rounded-xl bg-slate-50 p-4 text-sm text-slate-500">
        Chưa có dữ liệu câu trả lời sai cho đề thi này.
      </p>
    )
  }

  return (
    <div className="mt-4 max-w-full overflow-x-auto rounded-xl border border-slate-200">
      <table className="w-full min-w-[440px] text-left text-sm">
        <thead className="bg-slate-50 text-[11px] font-bold uppercase tracking-wide text-slate-500">
          <tr>
            <th className="px-3 py-3">Câu</th>
            <th className="px-3 py-3">Nội dung</th>
            <th className="px-3 py-3 text-right">Sai</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-slate-100">
          {statistics.top_wrong.map((question) => (
            <tr key={`${exam.Id}-${question.QuestionNo}`}>
              <td className="px-3 py-3 font-semibold text-slate-800">
                {question.QuestionNo}
              </td>
              <td className="max-w-72 px-3 py-3 text-slate-600">
                <span className="line-clamp-2">{question.Content}</span>
              </td>
              <td className="px-3 py-3 text-right font-semibold tabular-nums text-red-700">
                {question.WrongCount}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}

function StatisticsError({
  message,
  onRetry,
}: {
  message: string
  onRetry: () => void
}) {
  return (
    <div
      className="flex items-start gap-3 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800"
      role="alert"
    >
      <AlertCircle aria-hidden="true" className="mt-0.5 size-4 shrink-0" />
      <div className="min-w-0">
        <p>{message}</p>
        <Button className="mt-3" onClick={onRetry} size="sm" variant="outline">
          Thử tải lại
        </Button>
      </div>
    </div>
  )
}
