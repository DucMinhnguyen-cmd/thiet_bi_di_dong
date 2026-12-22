const API_BASE_URL = (import.meta.env.VITE_API_URL ?? "").replace(/\/$/, "")
const EXAMS_URL = `${API_BASE_URL}/api/v1/exams`

export type ExamStatus = "draft" | "published" | "closed"

export interface ExamListItem {
  Id: number
  Title: string
  Description: string | null
  DurationMinutes: number
  Status: ExamStatus
  CreatedAt: string
  PublishedAt: string | null
  QuestionCount: number
}

export interface ExamOption {
  Label: string
  Content: string
}

export interface ExamQuestion {
  Id: number
  QuestionNo: number
  Content: string
  CorrectLabel: string
  Hint: string
  ShuffleAnswers: boolean | number | null
  options: ExamOption[]
}

export interface ExamPassage {
  Id: number
  Title: string
  ContentHtml: string
  OrderIndex: number
}

export interface ExamGroup {
  Id: number
  Title: string
  ShuffleQuestions: boolean | number
  OrderIndex: number
  passages: ExamPassage[]
  questions: ExamQuestion[]
}

export interface ExamPart {
  Id: number
  PartNumber: number
  Direction: string
  ShuffleQuestions: boolean | number
  ShuffleAnswers: boolean | number
  groups: ExamGroup[]
  questions: ExamQuestion[]
}

export interface ExamPreview {
  exam: {
    Id: number
    Title: string
    Description: string | null
    DurationMinutes: number
    Status: ExamStatus
    SourceFileName: string
  }
  parts: ExamPart[]
}

export interface ExamStatistics {
  attempt_count: number
  average_correct: number
  top_wrong: Array<{
    QuestionNo: number
    Content: string
    WrongCount: number
  }>
}

export interface ExamUploadResult {
  id: number
  status: ExamStatus
  title: string
}

export class ExamApiError extends Error {
  readonly messages: string[]
  readonly status: number

  constructor(messages: string[], status: number) {
    super(messages.join("\n"))
    this.name = "ExamApiError"
    this.messages = messages
    this.status = status
  }
}

function errorMessages(detail: unknown): string[] {
  if (typeof detail === "string") {
    return [detail]
  }

  if (Array.isArray(detail)) {
    return detail.map((item) => {
      if (typeof item === "string") return item
      if (item && typeof item === "object" && "msg" in item) {
        return String(item.msg)
      }
      return "Dữ liệu gửi lên không hợp lệ."
    })
  }

  if (detail && typeof detail === "object" && "errors" in detail) {
    const errors = detail.errors
    if (Array.isArray(errors)) {
      return errors.map((item) => String(item))
    }
  }

  if (detail && typeof detail === "object" && "msg" in detail) {
    return [String(detail.msg)]
  }

  return ["Đã xảy ra lỗi khi kết nối với máy chủ."]
}

async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  const headers = new Headers(init.headers)
  const token = localStorage.getItem("access_token")
  if (token) {
    headers.set("Authorization", `Bearer ${token}`)
  }

  const response = await fetch(`${EXAMS_URL}${path}`, {
    ...init,
    headers,
  })
  const responseText = await response.text()
  let data: unknown

  if (responseText) {
    try {
      data = JSON.parse(responseText)
    } catch {
      data = responseText
    }
  }

  if (!response.ok) {
    const detail =
      data && typeof data === "object" && "detail" in data ? data.detail : data
    if (response.status === 401) {
      localStorage.removeItem("access_token")
      window.location.assign("/login")
    }
    throw new ExamApiError(errorMessages(detail), response.status)
  }

  return data as T
}

function jsonRequest(method: "PATCH" | "POST", body?: unknown): RequestInit {
  return {
    method,
    headers:
      body === undefined ? undefined : { "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  }
}

export const examsApi = {
  list: () => request<ExamListItem[]>("/"),
  preview: (examId: number) => request<ExamPreview>(`/${examId}`),
  upload: (file: File) => {
    const body = new FormData()
    body.append("file", file)
    return request<ExamUploadResult>("/upload", { method: "POST", body })
  },
  updateExam: (examId: number, body: Record<string, unknown>) =>
    request<{ id: number; updated: boolean }>(
      `/${examId}`,
      jsonRequest("PATCH", body),
    ),
  updatePart: (partId: number, body: Record<string, unknown>) =>
    request<{ id: number; updated: boolean }>(
      `/parts/${partId}`,
      jsonRequest("PATCH", body),
    ),
  updateGroup: (groupId: number, body: Record<string, unknown>) =>
    request<{ id: number; updated: boolean }>(
      `/groups/${groupId}`,
      jsonRequest("PATCH", body),
    ),
  updatePassage: (passageId: number, body: Record<string, unknown>) =>
    request<{ id: number; updated: boolean }>(
      `/passages/${passageId}`,
      jsonRequest("PATCH", body),
    ),
  updateQuestion: (questionId: number, body: Record<string, unknown>) =>
    request<{ id: number; updated: boolean }>(
      `/questions/${questionId}`,
      jsonRequest("PATCH", body),
    ),
  publish: (examId: number) =>
    request<{ id: number; status: ExamStatus }>(
      `/${examId}/publish`,
      jsonRequest("POST"),
    ),
  close: (examId: number) =>
    request<{ id: number; status: ExamStatus }>(
      `/${examId}/close`,
      jsonRequest("POST"),
    ),
  statistics: (examId: number) =>
    request<ExamStatistics>(`/${examId}/statistics`),
}
