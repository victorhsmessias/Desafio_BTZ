enum ConflictReason {
  stale('stale'),
  statusBlocked('status_blocked'),
  deleted('deleted'),
  invalid('invalid');

  const ConflictReason(this.value);

  final String value;

  static ConflictReason fromValue(String value) =>
      ConflictReason.values.firstWhere(
        (r) => r.value == value,
        orElse: () =>
            throw FormatException('Motivo de conflito desconhecido', value),
      );
}
