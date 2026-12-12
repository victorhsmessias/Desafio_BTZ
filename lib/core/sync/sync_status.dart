enum SyncStatus {
  synced('Sincronizado'),
  pending('Pendente'),
  conflict('Conflito');

  const SyncStatus(this.label);

  final String label;
}

enum SyncOperation {
  create('create'),
  update('update'),
  changeStatus('change_status'),
  delete('delete');

  const SyncOperation(this.value);

  final String value;

  static SyncOperation fromValue(String value) =>
      SyncOperation.values.firstWhere(
        (o) => o.value == value,
        orElse: () =>
            throw FormatException('Operação da fila desconhecida', value),
      );
}
