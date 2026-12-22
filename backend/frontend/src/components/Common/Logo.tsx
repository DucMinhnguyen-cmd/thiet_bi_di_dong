import { Link } from "@tanstack/react-router"
import { BookOpen } from "lucide-react"

import { cn } from "@/lib/utils"

interface LogoProps {
  variant?: "full" | "icon" | "responsive"
  className?: string
  asLink?: boolean
}

function LogoMark({ className }: { className?: string }) {
  return (
    <span
      className={cn(
        "grid size-8 shrink-0 place-items-center rounded-lg bg-[#1e3a8a] text-white",
        className,
      )}
    >
      <BookOpen aria-hidden="true" className="size-4" />
    </span>
  )
}

export function Logo({
  variant = "full",
  className,
  asLink = true,
}: LogoProps) {
  const content =
    variant === "icon" ? (
      <LogoMark className={className} />
    ) : (
      <div className={cn("flex items-center gap-2.5", className)}>
        <LogoMark />
        <span
          className={cn(
            "text-sm font-bold tracking-tight text-slate-900",
            variant === "responsive" && "group-data-[collapsible=icon]:hidden",
          )}
        >
          TOEIC <span className="text-teal-700">Reading</span>
        </span>
      </div>
    )

  if (!asLink) {
    return content
  }

  return (
    <Link aria-label="TOEIC Reading" to="/">
      {content}
    </Link>
  )
}
