// Acceptance harness: guest game client running in its own process, using the
// production HTTP rendezvous + direct/relay + secure channel code.
//
// Scenarios:
//   full        join, choose faction, ready, wait for start, build when active,
//               end turn, then wait for "quit" on stdin
//   join-only   join and wait for "quit" on stdin
//   fail-invalid attempt a join with the supplied (invalid) code and exit

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/http_multiplayer_session_factory.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/serialization.dart';

import 'acceptance_util.dart';

Future<void> main(List<String> args) async {
  await _guestMain(args);
  exit(0);
}

Future<void> _guestMain(List<String> args) async {
  final args_ = parseArgs(args);
  final rendezvousBase = Uri.parse(requiredArg(args_, 'rendezvous'));
  final rendezvous = endpointParts(rendezvousBase.toString());
  final code = requiredArg(args_, 'code');
  final name = requiredArg(args_, 'name');
  final scenario = args_['scenario'] ?? 'full';
  final directTimeoutMs = intArg(args_, 'direct-timeout-ms', 400);

  final factory = HttpOnlineMultiplayerSessionFactory(
    rendezvousBaseUrl: rendezvousBase.toString(),
  );
  final client = factory.createClient(
    OnlineClientConfig(
      rendezvous: ServiceEndpoint(rendezvous.host, rendezvous.port),
      directConnectTimeout: Duration(milliseconds: directTimeoutMs),
      handshakeTimeout: const Duration(seconds: 10),
      relayConnectTimeout: const Duration(seconds: 5),
    ),
  );

  if (scenario == 'fail-invalid') {
    final result = await client.joinWithInvitation(
      invitationCode: code,
      displayName: name,
    );
    printJson('join-failed', <String, Object?>{
      'accepted': result.accepted,
      'message': result.message,
      'errorCode': result.error?.code.name,
    });
    await client.dispose();
    return;
  }

  final result = await client.joinWithInvitation(
    invitationCode: code,
    displayName: name,
  );
  if (!result.accepted) {
    printJson('join-failed', <String, Object?>{
      'accepted': result.accepted,
      'message': result.message,
      'errorCode': result.error?.code.name,
    });
    await client.dispose();
    return;
  }

  printJson('joined', <String, Object?>{
    'route': client.route?.name,
    'playerId': client.localPlayerId,
    'lobby': LobbyCodec.toJson(client.lobbyState!),
  });

  if (scenario != 'join-only') {
    final faction = await client.assignFaction(FactionId.houseDravenhold);
    printJson('faction-result', <String, Object?>{
      'accepted': faction.accepted,
      'message': faction.message,
      if (faction.error != null) 'errorCode': faction.error!.code.name,
    });
    if (!faction.accepted) exit(1);

    final ready = await client.setReady(true);
    printJson('ready-result', <String, Object?>{
      'accepted': ready.accepted,
      'message': ready.message,
      if (ready.error != null) 'errorCode': ready.error!.code.name,
    });
    if (!ready.accepted) exit(1);

    printJson('guest-ready', <String, Object?>{
      'lobby': LobbyCodec.toJson(client.lobbyState!),
    });
  }

  if (scenario == 'full') {
    await waitUntil(
      () =>
          client.lobbyState?.status == LobbyStatus.started ||
          client.gameState != null,
      timeout: const Duration(seconds: 20),
      reason: 'Timed out waiting for the host to start the game.',
    );
    final started = client.gameState;
    if (started == null) {
      stderr.writeln('Game started but no game state was received.');
      exit(1);
    }
    printJson('game-started', <String, Object?>{
      'gameState': GameStateCodec.toJson(started),
    });

    await waitUntil(
      () => client.gameState?.activePlayerId == client.localPlayerId,
      timeout: const Duration(seconds: 20),
      reason: 'Timed out waiting for the guest turn.',
    );
    final active = client.gameState!;
    final settlement = active.domainOf(client.localPlayerId!).settlements.first;
    final build = await client.submitGameCommand(
      GameCommandRequest.constructBuilding(
        settlementId: settlement.id,
        buildingType: BuildingType.lumberCamp,
      ),
    );
    printJson('build-result', <String, Object?>{
      'accepted': build.accepted,
      'message': build.message,
      if (build.error != null) 'errorCode': build.error!.code.name,
      'gameState': client.gameState == null
          ? null
          : GameStateCodec.toJson(client.gameState!),
    });
    if (!build.accepted) exit(1);

    final end = await client.submitGameCommand(
      const GameCommandRequest.endTurn(),
    );
    printJson('end-turn-result', <String, Object?>{
      'accepted': end.accepted,
      'message': end.message,
      if (end.error != null) 'errorCode': end.error!.code.name,
    });
    if (!end.accepted) exit(1);

    await waitUntil(
      () => client.gameState?.activePlayerId == client.lobbyState?.hostId,
      timeout: const Duration(seconds: 20),
      reason: 'Timed out waiting for the host turn.',
    );
    printJson('turn-passed', <String, Object?>{
      'gameState': GameStateCodec.toJson(client.gameState!),
    });
  }

  final exited = Completer<void>();
  stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          if (line.trim() == 'quit' && !exited.isCompleted) exited.complete();
        },
        onDone: () {
          if (!exited.isCompleted) exited.complete();
        },
      );
  await exited.future;
  await client.disconnect();
  printJson('guest-disconnected', <String, Object?>{
    'message': 'Guest disconnected.',
  });
}
