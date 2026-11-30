import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Profile',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: .fromSeed(seedColor: Colors.blue)),
      home: const ProfileScreen(),
    );
  }
}

// Bảng màu dùng chung
const kBackground = Color(0xFFF8FAFC);
const kTextDark = Color(0xFF0F172A);
const kTextGrey = Color(0xFF64748B);
const kTextSlate = Color(0xFF475569);
const kTextSlateDark = Color(0xFF334155);
const kLightGrey = Color(0xFFF1F5F9);
const kBorderGrey = Color(0xFFE2E8F0);

// Font Inter: cỡ chữ, độ đậm, màu, line-height (px)
TextStyle inter(
  double size,
  FontWeight weight,
  Color color,
  double lineHeight,
) {
  return GoogleFonts.inter(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: lineHeight / size,
  );
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      // Cuộn được vì trang cao 1186px
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 44, 24, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 24, // gap 24 giữa các phần
          children: const [
            _TopBar(),
            _ProfileHeader(),
            _StatsCard(),
            _AboutMe(),
            _Skills(),
            _FeaturedProjects(),
            _ContactCard(),
          ],
        ),
      ),
    );
  }
}

// ===== 1. TopBar: nút quay lại, tiêu đề, nút chia sẻ (cao 48) =====
class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const _SquareButton(icon: Icons.arrow_back_ios_new),
        Text('Profile', style: inter(18, FontWeight.w700, kTextDark, 22)),
        const _SquareButton(icon: Icons.share),
      ],
    );
  }
}

// Nút vuông 48×48, nền trắng, viền 1px #E2E8F0, bo 12
class _SquareButton extends StatelessWidget {
  const _SquareButton({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: kBorderGrey),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 20, color: kTextDark),
    );
  }
}

// ===== 2. Profile Header: avatar, tên, chức danh, vị trí (gap 8) =====
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 8,
      children: [
        const _Avatar(),
        Text('Alex Rivers', style: inter(24, FontWeight.w700, kTextDark, 29)),
        Text(
          'Lead Mobile Engineer',
          style: inter(15, FontWeight.w500, kTextGrey, 18),
        ),
        // Location pill: padding 6/14, gap 6, viền 1px, bo 20
        Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
          decoration: BoxDecoration(
            color: kLightGrey,
            border: Border.all(color: kBorderGrey),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              const Icon(Icons.location_on, size: 14, color: kTextSlate),
              Text(
                'Tokyo, Japan',
                style: inter(13, FontWeight.w600, kTextSlate, 16),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// Avatar 140: nền tròn #E2E8F0 + ảnh 128 viền trắng 3 + huy hiệu 32
class _Avatar extends StatelessWidget {
  const _Avatar();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 140,
      height: 140,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Neutral ring: hình tròn tô kín
          Container(
            decoration: const BoxDecoration(
              color: kBorderGrey,
              shape: BoxShape.circle,
            ),
          ),
          // Portrait 128 ở giữa
          Container(
            width: 128,
            height: 128,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              image: const DecorationImage(
                image: AssetImage('assets/images/avatar.png'),
                fit: BoxFit.cover,
              ),
            ),
          ),
          // Verified badge: right 6, bottom 6
          Positioned(
            right: 6,
            bottom: 6,
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7),
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.check, size: 16, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

// ===== 3. Stats Card: padding 18/20, viền 1px, bóng 0 8 18, bo 20 =====
class _StatsCard extends StatelessWidget {
  const _StatsCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: kLightGrey),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D0F1729), // rgba(15, 23, 41, 0.05)
            offset: Offset(0, 8),
            blurRadius: 18,
          ),
        ],
      ),
      child: const Row(
        children: [
          Expanded(
            child: _Statistic(value: '148', label: 'Projects'),
          ),
          _VerticalDivider(),
          Expanded(
            child: _Statistic(value: '9 Yrs', label: 'Experience'),
          ),
          _VerticalDivider(),
          Expanded(
            child: _Statistic(value: '4.9', label: 'Rating'),
          ),
        ],
      ),
    );
  }
}

// Một ô thống kê: số 20 w700 + nhãn 12 w500 (gap 4)
class _Statistic extends StatelessWidget {
  const _Statistic({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 4,
      children: [
        Text(value, style: inter(20, FontWeight.w700, kTextDark, 24)),
        Text(label, style: inter(12, FontWeight.w500, kTextGrey, 15)),
      ],
    );
  }
}

// Đường kẻ dọc 1×28 #E2E8F0
class _VerticalDivider extends StatelessWidget {
  const _VerticalDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 28, color: kBorderGrey);
  }
}

// Tiêu đề mục: 17 w700, line-height 21
class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: inter(17, FontWeight.w700, kTextDark, 21));
  }
}

// ===== 4. About Me (gap 8) =====
class _AboutMe extends StatelessWidget {
  const _AboutMe();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const _Heading('About Me'),
        Text(
          'Passionate Lead Mobile Engineer specialized in Flutter, Dart, and '
          'building high-performance cross-platform applications. Focused on '
          'elegant architecture, intuitive UX, and design systems.',
          style: inter(14, FontWeight.w400, kTextSlate, 21),
        ),
      ],
    );
  }
}

// ===== 5. Skills & Expertise: tiêu đề + Row 1 + Row 2 (gap 10) =====
class _Skills extends StatelessWidget {
  const _Skills();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        _Heading('Skills & Expertise'),
        // Row 1
        Row(
          spacing: 10,
          children: [
            _SkillChip(
              icon: Icons.flutter_dash,
              label: 'Flutter',
              color: Color(0xFF0369A1),
              background: Color(0xFFE0F2FE),
            ),
            _SkillChip(
              icon: Icons.code,
              label: 'Dart',
              color: Color(0xFF15803D),
              background: Color(0xFFDCFCE7),
            ),
            _SkillChip(
              icon: Icons.layers,
              label: 'Clean Arch',
              color: Color(0xFFBE123C),
              background: Color(0xFFFFE4E6),
            ),
          ],
        ),
        // Row 2
        Row(
          spacing: 10,
          children: [
            _SkillChip(
              icon: Icons.design_services,
              label: 'UI/UX',
              color: Color(0xFF7E22CE),
              background: Color(0xFFF3E8FF),
            ),
            _SkillChip(
              icon: Icons.local_fire_department,
              label: 'Firebase',
              color: Color(0xFFB45309),
              background: Color(0xFFFEF3C7),
            ),
          ],
        ),
      ],
    );
  }
}

// Chip kỹ năng: padding 8/14, gap 6, bo 14, icon 16, chữ 13 w600
class _SkillChip extends StatelessWidget {
  const _SkillChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(icon, size: 16, color: color),
          Text(label, style: inter(13, FontWeight.w600, color, 16)),
        ],
      ),
    );
  }
}

// ===== 6. Featured Projects: tiêu đề + 2 thẻ Expanded (gap 12) =====
class _FeaturedProjects extends StatelessWidget {
  const _FeaturedProjects();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        _Heading('Featured Projects'),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: _ProjectCard(
                image: 'assets/images/project_eshop.png',
                title: 'E-Shop Flutter',
                subtitle: 'Mobile App • 2026',
              ),
            ),
            Expanded(
              child: _ProjectCard(
                image: 'assets/images/project.png',
                title: 'Crypto Vault',
                subtitle: 'Finance • Clean Arch',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// Thẻ dự án 165×145: viền 1px, bóng 0 4 10, bo 16, ảnh cao 85
class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.image,
    required this.title,
    required this.subtitle,
  });

  final String image;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 145,
      clipBehavior: Clip.antiAlias, // cắt ảnh theo góc bo
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: kBorderGrey),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F1729), // rgba(15, 23, 41, 0.04)
            offset: Offset(0, 4),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Image.asset(image, height: 85, fit: BoxFit.cover),
          // Nội dung: padding 8 / 10 / 10, gap 2
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(title, style: inter(13, FontWeight.w700, kTextDark, 16)),
                Text(
                  subtitle,
                  style: inter(12, FontWeight.w500, kTextGrey, 16),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ===== 7. Contact Card: viền 1px, bóng 0 4 12, bo 20 =====
class _ContactCard extends StatelessWidget {
  const _ContactCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: kBorderGrey),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F1729), // rgba(15, 23, 41, 0.04)
            offset: Offset(0, 4),
            blurRadius: 12,
          ),
        ],
      ),
      child: Column(
        children: [
          // Dòng tiêu đề: ô icon #F1F5F9, chữ 14 w700
          _ContactRow(
            icon: Icons.alternate_email,
            iconColor: kTextSlateDark,
            boxColor: kLightGrey,
            text: 'Contact Information',
            textStyle: inter(14, FontWeight.w700, kTextDark, 17),
          ),
          const _ContactDivider(),
          _ContactRow(
            icon: Icons.email,
            iconColor: kTextSlate,
            boxColor: kBackground,
            text: 'alex.rivers@email.com',
            textStyle: inter(14, FontWeight.w500, kTextSlateDark, 17),
          ),
          const _ContactDivider(),
          _ContactRow(
            icon: Icons.phone,
            iconColor: kTextSlate,
            boxColor: kBackground,
            text: '+81 (90) 1234-5678',
            textStyle: inter(14, FontWeight.w500, kTextSlateDark, 17),
          ),
        ],
      ),
    );
  }
}

// Divider 1px #F1F5F9
class _ContactDivider extends StatelessWidget {
  const _ContactDivider();

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, color: kLightGrey);
  }
}

// Dòng liên hệ: padding 14/16, ô icon 34×34 bo 10 + chữ (gap 14), mũi tên 20
class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.icon,
    required this.iconColor,
    required this.boxColor,
    required this.text,
    required this.textStyle,
  });

  final IconData icon;
  final Color iconColor;
  final Color boxColor;
  final String text;
  final TextStyle textStyle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            spacing: 14,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: boxColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              Text(text, style: textStyle),
            ],
          ),
          const Icon(Icons.chevron_right, size: 20, color: kTextGrey),
        ],
      ),
    );
  }
}
