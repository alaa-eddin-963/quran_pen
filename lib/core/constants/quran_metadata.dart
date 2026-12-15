/// Navigation metadata for the 604-page Madinah Mushaf (Hafs).
///
/// This file contains ONLY navigation data (surah names and the page on which
/// each surah / juz starts). It contains no Quranic text.
library;

const int kPageCount = 604;

/// Width / height of a mushaf page: the page size of the King Fahd Complex
/// Hafs files (382.68 × 547.09 pt), which every bundled page image shares.
/// Annotations are stored relative to the page box, so this must not change
/// once users have annotated pages.
const double kPageAspectRatio = 382.68 / 547.09;

class SurahInfo {
  const SurahInfo(this.number, this.nameAr, this.startPage);
  final int number;
  final String nameAr;
  final int startPage;
}

class JuzInfo {
  const JuzInfo(this.number, this.startPage);
  final int number;
  final int startPage;
}

const List<SurahInfo> kSurahs = [
  SurahInfo(1, 'الفاتحة', 1),
  SurahInfo(2, 'البقرة', 2),
  SurahInfo(3, 'آل عمران', 50),
  SurahInfo(4, 'النساء', 77),
  SurahInfo(5, 'المائدة', 106),
  SurahInfo(6, 'الأنعام', 128),
  SurahInfo(7, 'الأعراف', 151),
  SurahInfo(8, 'الأنفال', 177),
  SurahInfo(9, 'التوبة', 187),
  SurahInfo(10, 'يونس', 208),
  SurahInfo(11, 'هود', 221),
  SurahInfo(12, 'يوسف', 235),
  SurahInfo(13, 'الرعد', 249),
  SurahInfo(14, 'إبراهيم', 255),
  SurahInfo(15, 'الحجر', 262),
  SurahInfo(16, 'النحل', 267),
  SurahInfo(17, 'الإسراء', 282),
  SurahInfo(18, 'الكهف', 293),
  SurahInfo(19, 'مريم', 305),
  SurahInfo(20, 'طه', 312),
  SurahInfo(21, 'الأنبياء', 322),
  SurahInfo(22, 'الحج', 332),
  SurahInfo(23, 'المؤمنون', 342),
  SurahInfo(24, 'النور', 350),
  SurahInfo(25, 'الفرقان', 359),
  SurahInfo(26, 'الشعراء', 367),
  SurahInfo(27, 'النمل', 377),
  SurahInfo(28, 'القصص', 385),
  SurahInfo(29, 'العنكبوت', 396),
  SurahInfo(30, 'الروم', 404),
  SurahInfo(31, 'لقمان', 411),
  SurahInfo(32, 'السجدة', 415),
  SurahInfo(33, 'الأحزاب', 418),
  SurahInfo(34, 'سبأ', 428),
  SurahInfo(35, 'فاطر', 434),
  SurahInfo(36, 'يس', 440),
  SurahInfo(37, 'الصافات', 446),
  SurahInfo(38, 'ص', 453),
  SurahInfo(39, 'الزمر', 458),
  SurahInfo(40, 'غافر', 467),
  SurahInfo(41, 'فصلت', 477),
  SurahInfo(42, 'الشورى', 483),
  SurahInfo(43, 'الزخرف', 489),
  SurahInfo(44, 'الدخان', 496),
  SurahInfo(45, 'الجاثية', 499),
  SurahInfo(46, 'الأحقاف', 502),
  SurahInfo(47, 'محمد', 507),
  SurahInfo(48, 'الفتح', 511),
  SurahInfo(49, 'الحجرات', 515),
  SurahInfo(50, 'ق', 518),
  SurahInfo(51, 'الذاريات', 520),
  SurahInfo(52, 'الطور', 523),
  SurahInfo(53, 'النجم', 526),
  SurahInfo(54, 'القمر', 528),
  SurahInfo(55, 'الرحمن', 531),
  SurahInfo(56, 'الواقعة', 534),
  SurahInfo(57, 'الحديد', 537),
  SurahInfo(58, 'المجادلة', 542),
  SurahInfo(59, 'الحشر', 545),
  SurahInfo(60, 'الممتحنة', 549),
  SurahInfo(61, 'الصف', 551),
  SurahInfo(62, 'الجمعة', 553),
  SurahInfo(63, 'المنافقون', 554),
  SurahInfo(64, 'التغابن', 556),
  SurahInfo(65, 'الطلاق', 558),
  SurahInfo(66, 'التحريم', 560),
  SurahInfo(67, 'الملك', 562),
  SurahInfo(68, 'القلم', 564),
  SurahInfo(69, 'الحاقة', 566),
  SurahInfo(70, 'المعارج', 568),
  SurahInfo(71, 'نوح', 570),
  SurahInfo(72, 'الجن', 572),
  SurahInfo(73, 'المزمل', 574),
  SurahInfo(74, 'المدثر', 575),
  SurahInfo(75, 'القيامة', 577),
  SurahInfo(76, 'الإنسان', 578),
  SurahInfo(77, 'المرسلات', 580),
  SurahInfo(78, 'النبأ', 582),
  SurahInfo(79, 'النازعات', 583),
  SurahInfo(80, 'عبس', 585),
  SurahInfo(81, 'التكوير', 586),
  SurahInfo(82, 'الانفطار', 587),
  SurahInfo(83, 'المطففين', 587),
  SurahInfo(84, 'الانشقاق', 589),
  SurahInfo(85, 'البروج', 590),
  SurahInfo(86, 'الطارق', 591),
  SurahInfo(87, 'الأعلى', 591),
  SurahInfo(88, 'الغاشية', 592),
  SurahInfo(89, 'الفجر', 593),
  SurahInfo(90, 'البلد', 594),
  SurahInfo(91, 'الشمس', 595),
  SurahInfo(92, 'الليل', 595),
  SurahInfo(93, 'الضحى', 596),
  SurahInfo(94, 'الشرح', 596),
  SurahInfo(95, 'التين', 597),
  SurahInfo(96, 'العلق', 597),
  SurahInfo(97, 'القدر', 598),
  SurahInfo(98, 'البينة', 598),
  SurahInfo(99, 'الزلزلة', 599),
  SurahInfo(100, 'العاديات', 599),
  SurahInfo(101, 'القارعة', 600),
  SurahInfo(102, 'التكاثر', 600),
  SurahInfo(103, 'العصر', 601),
  SurahInfo(104, 'الهمزة', 601),
  SurahInfo(105, 'الفيل', 601),
  SurahInfo(106, 'قريش', 602),
  SurahInfo(107, 'الماعون', 602),
  SurahInfo(108, 'الكوثر', 602),
  SurahInfo(109, 'الكافرون', 603),
  SurahInfo(110, 'النصر', 603),
  SurahInfo(111, 'المسد', 603),
  SurahInfo(112, 'الإخلاص', 604),
  SurahInfo(113, 'الفلق', 604),
  SurahInfo(114, 'الناس', 604),
];

const List<JuzInfo> kJuzList = [
  JuzInfo(1, 1),
  JuzInfo(2, 22),
  JuzInfo(3, 42),
  JuzInfo(4, 62),
  JuzInfo(5, 82),
  JuzInfo(6, 102),
  JuzInfo(7, 122),
  JuzInfo(8, 142),
  JuzInfo(9, 162),
  JuzInfo(10, 182),
  JuzInfo(11, 202),
  JuzInfo(12, 222),
  JuzInfo(13, 242),
  JuzInfo(14, 262),
  JuzInfo(15, 282),
  JuzInfo(16, 302),
  JuzInfo(17, 322),
  JuzInfo(18, 342),
  JuzInfo(19, 362),
  JuzInfo(20, 382),
  JuzInfo(21, 402),
  JuzInfo(22, 422),
  JuzInfo(23, 442),
  JuzInfo(24, 462),
  JuzInfo(25, 482),
  JuzInfo(26, 502),
  JuzInfo(27, 522),
  JuzInfo(28, 542),
  JuzInfo(29, 562),
  JuzInfo(30, 582),
];

/// The surah that is open at the top of [page] (the last surah that starts on
/// or before the page; the first one that starts on the page wins if several
/// share it, so we scan from the end and prefer the *first* on the page).
SurahInfo surahForPage(int page) {
  SurahInfo result = kSurahs.first;
  for (final s in kSurahs) {
    if (s.startPage <= page) {
      result = s;
    } else {
      break;
    }
  }
  // Several short surahs can start on one page; show the first of them.
  for (final s in kSurahs) {
    if (s.startPage == result.startPage) return s;
  }
  return result;
}

JuzInfo juzForPage(int page) {
  JuzInfo result = kJuzList.first;
  for (final j in kJuzList) {
    if (j.startPage <= page) result = j;
  }
  return result;
}

int clampPage(int page) => page.clamp(1, kPageCount);
