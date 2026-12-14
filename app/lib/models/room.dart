class RoomSeat {
  const RoomSeat({
    required this.seat,
    this.userId,
    required this.name,
    this.isAI = false,
    this.difficulty,
    this.ready = false,
    this.connected = true,
    this.color = '#356AC3',
  });

  final int seat;
  final String? userId;
  final String name;
  final bool isAI;
  final String? difficulty;
  final bool ready;
  final bool connected;
  final String color;

  factory RoomSeat.fromJson(Map<String, dynamic> json) => RoomSeat(
        seat: (json['seat'] as num).toInt(),
        userId: json['userId'] as String?,
        name: json['name'] as String? ?? 'Player',
        isAI: json['isAI'] as bool? ?? false,
        difficulty: json['difficulty'] as String?,
        ready: json['ready'] as bool? ?? false,
        connected: json['connected'] as bool? ?? true,
        color: json['color'] as String? ?? '#356AC3',
      );
}

class RoomView {
  const RoomView({
    required this.id,
    required this.code,
    required this.mode,
    required this.visibility,
    required this.status,
    required this.hostId,
    required this.seats,
    required this.canStart,
    this.createdAt,
  });

  final String id;
  final String code;
  final int mode;
  final String visibility;
  final String status;
  final String hostId;
  final List<RoomSeat> seats;
  final bool canStart;
  final String? createdAt;

  bool get isWaiting => status == 'waiting';
  bool get isActive => status == 'active';
  bool get isFull => seats.length >= mode;
  bool isHost(String? userId) => userId != null && hostId == userId;

  RoomSeat? seatOf(String? userId) {
    if (userId == null) return null;
    for (final seat in seats) {
      if (seat.userId == userId) return seat;
    }
    return null;
  }

  factory RoomView.fromJson(Map<String, dynamic> json) => RoomView(
        id: json['id'] as String,
        code: json['code'] as String? ?? '------',
        mode: (json['mode'] as num?)?.toInt() ?? 4,
        visibility: json['visibility'] as String? ?? 'private',
        status: json['status'] as String? ?? 'waiting',
        hostId: json['hostId'] as String? ?? '',
        seats: (json['seats'] as List? ?? [])
            .whereType<Map>()
            .map((e) => RoomSeat.fromJson(Map<String, dynamic>.from(e)))
            .toList()
          ..sort((a, b) => a.seat.compareTo(b.seat)),
        canStart: json['canStart'] as bool? ?? false,
        createdAt: json['createdAt'] as String?,
      );
}
