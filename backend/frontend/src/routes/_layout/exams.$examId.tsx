import { useQuery, useQueryClient } from "@tanstack/react-query"
import { createFileRoute, Link } from "@tanstack/react-router"
import { AlertCircle, ArrowLeft, LoaderCircle } from "lucide-react"
import { useState } from "react"
import { toast } from "sonner"

import { ExamEditor } from "@/components/Exams/ExamEditor"
import { Button } from "@/components/ui/button"
import { examsApi } from "@/services/exams"

export const Route = createFileRoute("/_layout/exams/$examId")({
  component: ExamReview,
  head: () => ({
    meta: [{ title: "Rà soát đề thi - TOEIC Reading" }],
  }),
})

function ExamReview() {
  const { examId: rawExamId } = Route.useParams()
  const examId = Number(rawExamId)
  const queryClient = useQueryClient()
  const [busyKey, setBusyKey] = useState<string | null>(null)

  const previewQuery = useQuery({
    queryKey: ["exam", examId],
    queryFn: () => examsApi.preview(examId),
    enabled: Number.isSafeInteger(examId) && examId > 0,
  })

  async function performAction(
    key: string,
    successMessage: string,
    action: () => Promise<unknown>,
  ) {
    setBusyKey(key)
    try {
      await action()
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["exam", examId] }),
        queryClient.invalidateQueries({ queryKey: ["exams"] }),
        queryClient.invalidateQueries({ queryKey: ["exam-statistics"] }),
      ])
      toast.success(successMessage)
    } catch (error) {
      const message =
        error instanceof Error ? error.message : "Không thể hoàn tất thao tác."
      toast.error(message)
    } finally {
      setBusyKey(null)
    }
  }

  function publishExam() {
    void performAction("publish", "Đề thi đã được xuất bản.", () =>
      examsApi.publish(examId),
    )
  }

  function closeExam() {
    if (
      !window.confirm(
        "Đóng đề thi này? Sau khi đóng, không thể chỉnh sửa hoặc xuất bản lại.",
      )
    ) {
      return
    }
    void performAction("close", "Đã đóng ca thi.", () => examsApi.close(examId))
  }

  return (
    <div className="min-w-0 w-full space-y-5 pb-10">
      <Button asChild size="sm" variant="ghost">
        <Link to="/exams">
          <ArrowLeft aria-hidden="true" />
          Quay lại danh sách
        </Link>
      </Button>

      {previewQuery.isPending ? (
        <div className="flex items-center justify-center gap-2 rounded-2xl border border-slate-200 bg-white py-20 text-sm text-slate-500">
          <LoaderCircle aria-hidden="true" className="size-4 animate-spin" />
          Đang tải nội dung đề...
        </div>
      ) : previewQuery.isError ? (
        <div
          className="flex items-start gap-3 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800"
          role="alert"
        >
          <AlertCircle aria-hidden="true" className="mt-0.5 size-4 shrink-0" />
          <div>
            <p className="font-bold">Không thể mở đề thi.</p>
            <p className="mt-1">{previewQuery.error.message}</p>
            <Button
              className="mt-3"
              onClick={() => void previewQuery.refetch()}
              size="sm"
              variant="outline"
            >
              Thử lại
            </Button>
          </div>
        </div>
      ) : (
        <ExamEditor
          busyKey={busyKey}
          onClose={closeExam}
          onPublish={publishExam}
          onSave={performAction}
          preview={previewQuery.data}
        />
      )}
    </div>
  )
}
