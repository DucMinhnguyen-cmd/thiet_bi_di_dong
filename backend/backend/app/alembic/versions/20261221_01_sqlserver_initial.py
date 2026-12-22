"""Create SQL Server TOEIC database schema.

Revision ID: 20261221_01
Revises:
Create Date: 2026-12-21
"""

from alembic import op


revision = "20261221_01"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
    CREATE TABLE Users (
        Id UNIQUEIDENTIFIER NOT NULL PRIMARY KEY DEFAULT NEWSEQUENTIALID(),
        Email NVARCHAR(255) NOT NULL UNIQUE,
        PasswordHash NVARCHAR(255) NOT NULL,
        FullName NVARCHAR(255) NULL,
        StudentCode VARCHAR(20) NULL,
        IsSuperuser BIT NOT NULL DEFAULT 0,
        IsActive BIT NOT NULL DEFAULT 1,
        CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()
    )
    """)
    op.execute("""
    CREATE TABLE Exams (
        Id INT IDENTITY PRIMARY KEY,
        Title NVARCHAR(255) NOT NULL,
        Description NVARCHAR(1000) NULL,
        DurationMinutes INT NOT NULL CHECK (DurationMinutes > 0),
        TagPrefix VARCHAR(20) NOT NULL,
        SourceFileName NVARCHAR(255) NOT NULL,
        Status VARCHAR(10) NOT NULL DEFAULT 'draft'
            CHECK (Status IN ('draft', 'published', 'closed')),
        CreatedBy UNIQUEIDENTIFIER NOT NULL REFERENCES Users(Id),
        CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
        PublishedAt DATETIME2 NULL
    )
    """)
    op.execute("""
    CREATE TABLE ExamParts (
        Id INT IDENTITY PRIMARY KEY,
        ExamId INT NOT NULL REFERENCES Exams(Id) ON DELETE CASCADE,
        PartNumber TINYINT NOT NULL CHECK (PartNumber IN (5, 6, 7)),
        Direction NVARCHAR(MAX) NULL,
        ShuffleQuestions BIT NOT NULL,
        ShuffleAnswers BIT NOT NULL,
        UNIQUE (ExamId, PartNumber)
    )
    """)
    op.execute("""
    CREATE TABLE QuestionGroups (
        Id INT IDENTITY PRIMARY KEY,
        PartId INT NOT NULL REFERENCES ExamParts(Id) ON DELETE CASCADE,
        Title NVARCHAR(500) NOT NULL,
        ShuffleQuestions BIT NOT NULL DEFAULT 0,
        OrderIndex INT NOT NULL
    )
    """)
    op.execute("""
    CREATE TABLE Passages (
        Id INT IDENTITY PRIMARY KEY,
        GroupId INT NOT NULL REFERENCES QuestionGroups(Id) ON DELETE CASCADE,
        Title NVARCHAR(255) NULL,
        ContentHtml NVARCHAR(MAX) NOT NULL,
        OrderIndex INT NOT NULL
    )
    """)
    op.execute("""
    CREATE TABLE Questions (
        Id INT IDENTITY PRIMARY KEY,
        PartId INT NOT NULL REFERENCES ExamParts(Id) ON DELETE CASCADE,
        GroupId INT NULL REFERENCES QuestionGroups(Id),
        QuestionNo INT NOT NULL,
        Content NVARCHAR(MAX) NOT NULL DEFAULT '',
        CorrectLabel CHAR(1) NOT NULL CHECK (CorrectLabel IN ('A', 'B', 'C', 'D')),
        Hint NVARCHAR(2000) NOT NULL,
        ShuffleAnswers BIT NULL,
        UNIQUE (PartId, QuestionNo)
    )
    """)
    op.execute("""
    CREATE TABLE Options (
        Id INT IDENTITY PRIMARY KEY,
        QuestionId INT NOT NULL REFERENCES Questions(Id) ON DELETE CASCADE,
        Label CHAR(1) NOT NULL CHECK (Label IN ('A', 'B', 'C', 'D')),
        Content NVARCHAR(1000) NOT NULL,
        UNIQUE (QuestionId, Label)
    )
    """)
    op.execute("""
    CREATE TABLE Attempts (
        Id INT IDENTITY PRIMARY KEY,
        ExamId INT NOT NULL REFERENCES Exams(Id),
        UserId UNIQUEIDENTIFIER NOT NULL REFERENCES Users(Id),
        StartedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
        DeadlineAt DATETIME2 NOT NULL,
        SubmittedAt DATETIME2 NULL,
        CorrectCount INT NULL,
        WrongCount INT NULL,
        SkippedCount INT NULL
    )
    """)
    op.execute("CREATE INDEX IX_Attempts_Exam ON Attempts (ExamId, SubmittedAt)")
    op.execute("""
    CREATE TABLE AttemptAnswers (
        AttemptId INT NOT NULL REFERENCES Attempts(Id) ON DELETE CASCADE,
        QuestionId INT NOT NULL REFERENCES Questions(Id),
        DisplayNo INT NOT NULL,
        OptionOrder CHAR(4) NOT NULL,
        SelectedLabel CHAR(1) NULL CHECK (SelectedLabel IN ('A', 'B', 'C', 'D')),
        IsCorrect BIT NULL,
        PRIMARY KEY (AttemptId, QuestionId)
    )
    """)
    op.execute("CREATE INDEX IX_AttemptAnswers_Question ON AttemptAnswers (QuestionId, IsCorrect)")


def downgrade() -> None:
    op.execute("DROP TABLE IF EXISTS AttemptAnswers")
    op.execute("DROP TABLE IF EXISTS Attempts")
    op.execute("DROP TABLE IF EXISTS Options")
    op.execute("DROP TABLE IF EXISTS Questions")
    op.execute("DROP TABLE IF EXISTS Passages")
    op.execute("DROP TABLE IF EXISTS QuestionGroups")
    op.execute("DROP TABLE IF EXISTS ExamParts")
    op.execute("DROP TABLE IF EXISTS Exams")
    op.execute("DROP TABLE IF EXISTS Users")
