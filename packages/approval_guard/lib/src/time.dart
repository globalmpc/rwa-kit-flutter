/// [seconds] since 1970 as a UTC time, or null for a time after the year 9999, which counts as
/// no limit.
DateTime? timeOf(BigInt seconds) => seconds >= _year10000
    ? null
    : DateTime.fromMillisecondsSinceEpoch(seconds.toInt() * 1000, isUtc: true);

/// 10000-01-01T00:00:00Z.
final BigInt _year10000 = BigInt.from(253402300800);
