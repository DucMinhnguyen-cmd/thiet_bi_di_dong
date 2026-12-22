import os
import re
from collections.abc import Generator
from urllib.parse import parse_qs, unquote_plus, urlsplit

test_database_url = os.environ.get("TEST_DATABASE_URL")
if not test_database_url:
    raise RuntimeError(
        "TEST_DATABASE_URL is required; pytest must use the dedicated TOEIC test database."
    )

odbc_connect = parse_qs(urlsplit(test_database_url).query).get("odbc_connect", [""])[0]
database_match = re.search(
    r"(?:^|;)DATABASE=([^;]+)",
    unquote_plus(odbc_connect),
    re.IGNORECASE,
)
if not database_match or database_match.group(1).lower() != "toeicexam_2386400035_test":
    raise RuntimeError("TEST_DATABASE_URL must point to ToeicExam_2386400035_Test.")

os.environ["DATABASE_URL"] = test_database_url

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import text  # noqa: E402
from sqlmodel import Session  # noqa: E402

from app.core.config import settings  # noqa: E402
from app.core.db import engine, init_db  # noqa: E402
from app.main import app  # noqa: E402
from tests.utils.user import authentication_token_from_email  # noqa: E402
from tests.utils.utils import get_superuser_token_headers  # noqa: E402


def clear_test_data(session: Session) -> None:
    for table in (
        "AttemptAnswers",
        "Attempts",
        "Options",
        "Questions",
        "Passages",
        "QuestionGroups",
        "ExamParts",
        "Exams",
        "Users",
    ):
        session.exec(text(f"DELETE FROM {table}"))
    session.commit()


@pytest.fixture(scope="session", autouse=True)
def db() -> Generator[Session]:
    with Session(engine) as session:
        clear_test_data(session)
        init_db(session)
        yield session
        clear_test_data(session)


@pytest.fixture(scope="module")
def client() -> Generator[TestClient]:
    with TestClient(app) as c:
        yield c


@pytest.fixture(scope="module")
def superuser_token_headers(client: TestClient) -> dict[str, str]:
    return get_superuser_token_headers(client)


@pytest.fixture(scope="module")
def normal_user_token_headers(client: TestClient, db: Session) -> dict[str, str]:
    return authentication_token_from_email(
        client=client, email=settings.EMAIL_TEST_USER, db=db
    )
