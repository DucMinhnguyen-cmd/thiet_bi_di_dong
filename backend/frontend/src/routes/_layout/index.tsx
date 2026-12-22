import { createFileRoute } from "@tanstack/react-router"

import { ExamManagement } from "@/components/Exams/ExamManagement"

export const Route = createFileRoute("/_layout/")({
  component: Dashboard,
  head: () => ({
    meta: [{ title: "Tổng quan - TOEIC Reading" }],
  }),
})

function Dashboard() {
  return <ExamManagement mode="dashboard" />
}
