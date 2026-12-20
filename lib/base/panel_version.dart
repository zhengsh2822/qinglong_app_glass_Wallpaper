/// 面板版本号值对象：所有「服务端版本门控」的唯一解析与比较实现。
///
/// 青龙面板的版本号偶尔带后缀，例如预发布版 `2.25.0-rc.8`。旧实现把三段
/// 直接拼成一个数字再解析，第三段带后缀时解析失败并兜底成 1，所有门控
/// 恒为 false，客户端整体退回最老的接口分支（2.25.0 适配时踩到）。
/// 这里按段取前导数字再逐段比较，后缀不影响大小判断。
class PanelVersion implements Comparable<PanelVersion> {
  /// 无法从版本字符串解析出任何数字时的取值，所有比较结果均为 false。
  static const PanelVersion unknown = PanelVersion._(0, 0, 0, false);

  /// 版本号尚未取到（null）时的取值，与旧实现一致按 2.10.0 处理。
  static const PanelVersion notFetched = PanelVersion._(2, 10, 0, true);

  final int major;
  final int minor;
  final int patch;

  /// 是否成功解析；为 false 时所有比较结果均为 false。
  final bool valid;

  const PanelVersion._(this.major, this.minor, this.patch, this.valid);

  /// 解析 `major.minor.patch`：
  /// - null 按 [notFetched] 处理；
  /// - 每段只取前导数字，`0-rc.8`、`11-beta` 这类后缀被忽略；
  /// - 不足三段（如 `2.13`），或任一段没有前导数字（`abc`、`v2.13.0`、空串）时
  ///   视为 [unknown]。旧实现在这些情况下分别因下标越界、解析失败被 catch，
  ///   结果同样是所有门控为 false。
  factory PanelVersion.parse(String? raw) {
    if (raw == null) return notFetched;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return unknown;

    final segments = trimmed.split('.');
    if (segments.length < 3) return unknown;

    final major = _leadingInt(segments[0]);
    final minor = _leadingInt(segments[1]);
    final patch = _leadingInt(segments[2]);
    if (major == null || minor == null || patch == null) return unknown;

    return PanelVersion._(major, minor, patch, true);
  }

  static final RegExp _leadingDigits = RegExp(r'^\d+');

  static int? _leadingInt(String segment) {
    final match = _leadingDigits.firstMatch(segment.trim());
    return match == null ? null : int.parse(match.group(0)!);
  }

  /// 当前版本是否不低于 `major.minor.patch`。
  bool isAtLeast(int major, int minor, [int patch = 0]) =>
      valid && compareTo(PanelVersion._(major, minor, patch, true)) >= 0;

  /// 当前版本是否严格高于 `major.minor.patch`。
  bool isGreaterThan(int major, int minor, [int patch = 0]) =>
      valid && compareTo(PanelVersion._(major, minor, patch, true)) > 0;

  @override
  int compareTo(PanelVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  @override
  bool operator ==(Object other) =>
      other is PanelVersion &&
      major == other.major &&
      minor == other.minor &&
      patch == other.patch &&
      valid == other.valid;

  @override
  int get hashCode => Object.hash(major, minor, patch, valid);

  @override
  String toString() => valid ? '$major.$minor.$patch' : 'unknown';
}
