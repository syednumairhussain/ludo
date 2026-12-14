import 'package:flutter/foundation.dart';

import '../engine/types.dart';
import '../models/room.dart';

/// Common surface for offline and online games so one screen can drive both.
abstract class GameController extends ChangeNotifier {
  GameState get state;
  List<LegalMove> get legalMoves;
  RoomView? get room => null;
  bool get ready;
  bool get busy => false;
  String? get error => null;
  bool get isOnline => false;
  bool get isFinished => ready && state.phase == GamePhase.finished;
  int get mySeat;
  String get myPlayerId;

  bool get isMyTurn => ready && state.currentPlayer.id == myPlayerId;

  bool get canRoll => ready && !busy && isMyTurn && state.phase == GamePhase.roll;

  List<int> get movableTokens =>
      isMyTurn && state.phase == GamePhase.move ? legalMoves.map((m) => m.token).toList() : const [];

  Future<void> roll();
  Future<void> move(int token);

  /// Surrender the current match (hand the seat to the bot for online games).
  Future<void> resign() async {}

  void clearError() {}
}
