/// Small helpers for decoding API JSON defensively.
typedef Json = Map<String, dynamic>;

Json asJson(Object? v) => (v as Map).cast<String, dynamic>();
List<Json> asJsonList(Object? v) => (v as List? ?? const []).map(asJson).toList();
double? asDouble(Object? v) => v == null ? null : (v as num).toDouble();
DateTime? asDate(Object? v) => v == null ? null : DateTime.parse(v as String);

/// A page of results from a list endpoint (`{ data, page, limit, total }`).
class Paged<T> {
  const Paged({required this.items, required this.page, required this.limit, required this.total});
  final List<T> items;
  final int page;
  final int limit;
  final int total;

  bool get hasMore => page * limit < total;

  factory Paged.fromJson(Json j, T Function(Json) parse) => Paged(
    items: asJsonList(j['data']).map(parse).toList(),
    page: j['page'] as int? ?? 1,
    limit: j['limit'] as int? ?? 20,
    total: j['total'] as int? ?? 0,
  );
}
