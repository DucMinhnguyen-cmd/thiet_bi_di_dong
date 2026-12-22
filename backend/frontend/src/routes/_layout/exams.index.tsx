import { createFileRoute } from "@tanstack/react-router"

import { ExamManagement } from "@/components/Exams/ExamManagement"

export const Route = createFileRoute("/_layout/exams/")({
  component: ExamList,
  head: () => ({
    meta: [{ title: "Đề thi - TOEIC Reading" }],
  }),
})

function ExamList() {
  return <ExamManagement mode="list" />
}
