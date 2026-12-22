# Hệ thống thi TOEIC Reading

Đồ án xây dựng hệ thống tổ chức bài thi TOEIC Reading trực tuyến, gồm API cho nghiệp vụ thi, website quản lý dành cho giảng viên và ứng dụng Android dành cho sinh viên. Dữ liệu được lưu trên Microsoft SQL Server.

## Chức năng chính

- Giảng viên đăng nhập, tải lên đề thi `.docx`, xem lỗi kiểm tra, xem trước và chỉnh sửa đề, xuất bản/đóng đề, xem thống kê.
- Sinh viên đăng ký/đăng nhập, xem đề đã xuất bản, làm bài có giới hạn thời gian, nộp bài và xem kết quả.
- API kiểm tra thời hạn và chấm bài ở phía máy chủ; đề gửi tới ứng dụng không kèm đáp án đúng hoặc gợi ý trước khi nộp.

## Cấu trúc thư mục

```text
2386400035_GiuaKy/
├── README.md
├── backend/
│   ├── backend/                 # FastAPI, SQLModel, Alembic và pytest
│   ├── frontend/                # Website giảng viên (React, TypeScript, Vite)
│   ├── packages/                # Các package dùng chung của template
│   ├── pyproject.toml
│   ├── uv.lock
│   └── bun.lock
└── frontend/                    # Ứng dụng Flutter cho sinh viên
```

## Công cụ cần cài

Các bước dưới đây dành cho Windows PowerShell:

- Microsoft SQL Server (local hoặc server mà máy chạy ứng dụng có quyền kết nối).
- Microsoft ODBC Driver 18 for SQL Server.
- Python 3.14 và [uv](https://docs.astral.sh/uv/). Phiên bản Python của dự án được ghim trong `backend/.python-version`.
- Node.js và [Bun](https://bun.sh/) để cài dependencies/chạy website theo `bun.lock`.
- Flutter SDK có Dart đáp ứng constraint trong `frontend/pubspec.yaml`; Android Studio/Android SDK nếu chạy trên máy ảo Android.
- `sqlcmd` nếu cần tạo database bằng các lệnh trong README.

Không cần Docker cho cách chạy này. Các file Docker Compose của template FastAPI vẫn cấu hình PostgreSQL; dự án này sử dụng SQL Server.

Các GitHub Actions đi kèm template cũng không thuộc cấu hình của đồ án này: một số job dùng PostgreSQL/Docker hoặc triển khai FastAPI Cloud, nên không được đưa vào gói mã nguồn để tránh chạy nhầm khi đẩy repository.

## 1. Tải mã nguồn và chuẩn bị SQL Server

Clone repository rồi mở PowerShell tại thư mục gốc vừa clone:

```powershell
git clone <URL-repository>
Set-Location <thu-muc-repository>
```

Ví dụ dưới đây dùng SQL Server instance `localhost\SITE1` và database phát triển `ToeicExam_2386400035_GK_v1`. Thay tên instance/database cho phù hợp với máy của giảng viên. Lệnh chỉ tạo database nếu database đó chưa có, không xóa database hiện hữu:

```powershell
sqlcmd -S "localhost\SITE1" -E -C -Q "IF DB_ID(N'ToeicExam_2386400035_GK_v1') IS NULL CREATE DATABASE [ToeicExam_2386400035_GK_v1];"
```

`-E` dùng Windows Authentication; tài khoản Windows hiện tại cần quyền kết nối và tạo database. Nếu database đã được tạo sẵn, bỏ qua lệnh này. Khi dùng SQL Server từ xa hoặc SQL Authentication, điều chỉnh `SERVER` và phương thức xác thực trong chuỗi kết nối ở bước kế tiếp.

## 2. Cấu hình kết nối và tài khoản giảng viên

Tạo file cục bộ `backend/.env` (không đưa file này lên GitHub). Cấu hình đọc biến môi trường tại API dùng file này khi các lệnh backend được chạy từ `backend/backend`.

Tạo khóa bí mật mới trong PowerShell:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(32))"
```

Tạo chuỗi kết nối SQL Server theo instance/database của bạn. Lệnh sẽ in ra giá trị đã URL-encode để đặt vào `DATABASE_URL`:

```powershell
$odbc = 'DRIVER={ODBC Driver 18 for SQL Server};SERVER=localhost\SITE1;DATABASE=ToeicExam_2386400035_GK_v1;Trusted_Connection=yes;TrustServerCertificate=yes'
$databaseUrl = 'mssql+pyodbc:///?odbc_connect=' + [uri]::EscapeDataString($odbc)
$databaseUrl
```

Điền file `backend/.env` với các giá trị riêng trên máy:

```dotenv
PROJECT_NAME=TOEIC Reading
FASTAPI_ENV=development
SECRET_KEY=<thay-bang-khoa-vua-tao>
FIRST_SUPERUSER=<email-giang-vien>
FIRST_SUPERUSER_PASSWORD=<mat-khau-manh-rieng>
FRONTEND_HOST=http://localhost:5173
DATABASE_URL=<dan-nguyen-gia-tri-mssql-vua-in>
```

Không dùng nguyên văn các giá trị trong dấu `<...>`. Không chia sẻ `SECRET_KEY`, mật khẩu hoặc file `.env`. Email/mật khẩu giảng viên được tạo từ `FIRST_SUPERUSER` và `FIRST_SUPERUSER_PASSWORD` của máy đang cài đặt; README không chứa tài khoản dùng chung.

## 3. Cài dependencies backend và khởi tạo database

Từ thư mục gốc của repository:

```powershell
Set-Location .\backend
uv python install 3.14
uv sync --locked
Set-Location .\backend
```

Sau lệnh cuối, PowerShell đang ở `backend/backend` (thư mục chứa `alembic.ini`). Chạy migration để tạo bảng trong database đã cấu hình, rồi khởi tạo tài khoản giảng viên:

```powershell
..\.venv\Scripts\python.exe -m alembic upgrade head
..\.venv\Scripts\python.exe -m app.initial_data
```

Migration tạo schema SQL Server. `app.initial_data` tạo tài khoản giảng viên nếu email cấu hình chưa có; lệnh này không nạp sẵn đề thi. Chỉ chạy migration trên database phát triển mà bạn chủ động chọn.

## 4. Chạy API FastAPI

Vẫn tại `backend/backend`, khởi động API:

```powershell
..\.venv\Scripts\python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

- API: `http://localhost:8000`
- Tài liệu API: `http://localhost:8000/docs`
- OpenAPI JSON: `http://localhost:8000/api/v1/openapi.json`

Giữ terminal này mở trong khi chạy website hoặc ứng dụng.

## 5. Cài dependencies và chạy website giảng viên

Mở terminal PowerShell khác tại thư mục gốc repository:

```powershell
Set-Location .\backend
bun install --frozen-lockfile
$env:VITE_API_URL = 'http://localhost:8000'
bun run dev
```

Mở `http://localhost:5173`. Website cần API đang chạy ở cổng 8000. Nếu thay địa chỉ website, cập nhật `FRONTEND_HOST` trong `backend/.env` cho khớp origin (gồm giao thức, hostname và cổng), rồi khởi động lại API.

## 6. Cài dependencies và chạy ứng dụng Flutter

Mở terminal khác tại thư mục gốc repository:

```powershell
Set-Location .\frontend
flutter pub get
flutter devices
flutter run -d <device-id>
```

Thay `<device-id>` bằng ID máy ảo/thiết bị hiển thị từ `flutter devices`. Trên Android Emulator, ứng dụng mặc định gọi API tại `http://10.0.2.2:8000/api/v1` (`10.0.2.2` là địa chỉ để máy ảo truy cập máy tính host). Trên nền tảng khác, địa chỉ mặc định là `http://127.0.0.1:8000/api/v1`.

Nếu cần chỉ định địa chỉ API khác, truyền compile-time define:

```powershell
flutter run -d <device-id> --dart-define=API_BASE_URL=http://<host>:8000/api/v1
```

Điện thoại thật cần dùng địa chỉ IP LAN của máy chạy API, cùng mạng và được firewall cho phép truy cập cổng 8000.

## 7. Nạp đề thi và sử dụng lần đầu

Database mới chỉ có schema và tài khoản giảng viên, không có đề thi mẫu. Đăng nhập website bằng email/mật khẩu đã đặt trong `backend/.env`, sau đó tải lên file `.docx` có tag theo định dạng mà parser của dự án hỗ trợ. Xem trước, chỉnh sửa nếu cần và xuất bản đề. Khi đề đã xuất bản, đăng ký/đăng nhập ở ứng dụng Flutter để làm bài.

Đề thi gốc không được tự động chép vào database khi khởi tạo project. Chỉ sử dụng file đề mà người vận hành có quyền sử dụng; không đưa thông tin đăng nhập hoặc dữ liệu nhạy cảm vào GitHub.

### Tài khoản giảng viên để kiểm tra

Mỗi lần cài đặt tạo tài khoản quản trị từ `FIRST_SUPERUSER` và `FIRST_SUPERUSER_PASSWORD` trong file `.env` của chính môi trường đó. Vì vậy, giảng viên clone project có thể tự đặt tài khoản khi làm theo hướng dẫn; repository không có mật khẩu dùng chung. Nếu cần giảng viên đăng nhập vào một bản chạy sẵn, phải cung cấp cả địa chỉ truy cập tới API/web đang được host và gửi thông tin đăng nhập qua kênh riêng. Địa chỉ `localhost` chỉ truy cập được trên máy đang chạy ứng dụng.

## Kiểm thử

### Backend

Bộ test backend **xóa dữ liệu trong các bảng thi và bảng người dùng** của database test trước/sau lượt chạy. Chỉ chạy trên database riêng có đúng tên `ToeicExam_2386400035_Test`; tuyệt đối không trỏ `TEST_DATABASE_URL` vào database phát triển hoặc database có dữ liệu cần giữ.

Tạo database test riêng nếu chưa có:

```powershell
sqlcmd -S "localhost\SITE1" -E -C -Q "IF DB_ID(N'ToeicExam_2386400035_Test') IS NULL CREATE DATABASE [ToeicExam_2386400035_Test];"
```

Từ thư mục gốc repository, đặt URL test và chạy migration/test:

```powershell
Set-Location .\backend\backend
$odbc = 'DRIVER={ODBC Driver 18 for SQL Server};SERVER=localhost\SITE1;DATABASE=ToeicExam_2386400035_Test;Trusted_Connection=yes;TrustServerCertificate=yes'
$env:TEST_DATABASE_URL = 'mssql+pyodbc:///?odbc_connect=' + [uri]::EscapeDataString($odbc)
$env:DATABASE_URL = $env:TEST_DATABASE_URL
..\.venv\Scripts\python.exe -m alembic upgrade head
..\.venv\Scripts\python.exe -m pytest -q
```

Test sẽ từ chối chạy nếu `TEST_DATABASE_URL` không trỏ đúng database test được chỉ định. Đóng terminal hoặc xóa biến môi trường sau khi kiểm thử:

```powershell
Remove-Item Env:TEST_DATABASE_URL -ErrorAction SilentlyContinue
Remove-Item Env:DATABASE_URL -ErrorAction SilentlyContinue
```

### Website và Flutter

```powershell
# Website: chạy từ backend
Set-Location .\backend
bun run --filter frontend build

# Flutter: chạy từ frontend
Set-Location ..\frontend
flutter analyze
flutter test
```

## Sự cố thường gặp

- **Không kết nối được SQL Server:** kiểm tra service/instance, quyền tài khoản Windows, ODBC Driver 18 và tên database trong `DATABASE_URL`.
- **Lỗi chứng chỉ TLS:** chuỗi ODBC mẫu bật `TrustServerCertificate=yes` cho môi trường phát triển. Với triển khai thực tế, cấu hình chứng chỉ phù hợp thay vì mặc định bỏ qua xác thực chứng chỉ.
- **Website báo lỗi CORS:** bảo đảm origin đang mở trong trình duyệt khớp `FRONTEND_HOST`; ví dụ `http://localhost:5173` khác với `http://127.0.0.1:5173`.
- **Ứng dụng Android không gọi được API:** xác nhận API đang chạy và dùng `10.0.2.2`, không dùng `localhost` bên trong Android Emulator.
- **Không thấy đề thi trong app:** cần tải đề lên từ website và xuất bản trước; database mới không được seed đề.

## Thiết kế giao diện

- [Thiết kế ứng dụng sinh viên](https://stitch.google.com/projects/13860655827262703395)
- [Thiết kế website giảng viên](https://stitch.google.com/projects/8809078517375573494)

Hai dự án Stitch hiện đặt ở chế độ private; người xem cần được cấp quyền truy cập.
