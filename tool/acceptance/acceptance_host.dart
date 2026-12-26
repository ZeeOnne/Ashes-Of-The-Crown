// Acceptance harness: player-hosted online game host running in its own
// process, using the production HTTP rendezvous + relay + secure channel code.
//
// Commands (one per line on stdin):
//   approve <requestId>          approve one pending join request
//   approve-pending              approve the oldest pending join request
//   host-ready                   mark the host player ready
//   start                        start the authoritative game
//   end-turn                     submit an endTurn intent as the host
//   state                        print lobby/game/pending state as JSON
//   stop                         dispose the session and exit

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/http_multiplayer_session_factory.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/serialization.dart';

import 'acceptance_util.dart';

Future<void> main(List<String> args) async {
  final args_ = parseArgs(args);
  final rendezvousBase = Uri.parse(requiredArg(args_, 'rendezvous'));
  final rendezvous = endpointParts(rendezvousBase.toString());
  final rendezvousEndpoint = ServiceEndpoint(rendezvous.host, rendezvous.port);
  final code = InvitationCode.parse(requiredArg(args_, 'code'));
  final sessionId = requiredArg(args_, 'session-id');
  final directPort = intArg(args_, 'direct-port', 0);
  final ttlMs = intArg(args_, 'ttl-ms', 600000);
  final relayRaw = args_['relay'];
  final bogusDirectRaw = args_['bogus-direct'];

  ServiceEndpoint? relay;
  if (relayRaw != null && relayRaw.isNotEmpty) {
    final parts = endpointParts(relayRaw);
    relay = ServiceEndpoint(parts.host, parts.port);
  }
  final advertised = <DirectEndpoint>[
    if (bogusDirectRaw != null && bogusDirectRaw.isNotEmpty)
      () {
        final parts = endpointParts(bogusDirectRaw);
        return DirectEndpoint(parts.host, parts.port);
      }(),
  ];

  final factory = HttpOnlineMultiplayerSessionFactory(
    rendezvousBaseUrl: rendezvousBase.toString(),
  );
  final host = factory.createHost(
    OnlineHostConfig(
      lobby: LobbyCreationConfig(
        lobbyId: 'acceptance-lobby',
        hostId: sessionId,
        hostDisplayName: 'Host',
        hostFactionId: FactionId.houseValtherion,
        maxPlayers: 4,
        difficulty: GameDifficulty.medium,
        seed: 20261223,
      ),
      invitationCode: code,
      rendezvous: rendezvousEndpoint,
      relay: relay,
      directPort: directPort,
      invitationTtl: Duration(milliseconds: ttlMs),
      advertisedDirectEndpoints: advertised,
      handshakeTimeout: const Duration(seconds: 10),
      grantTtl: const Duration(seconds: 30),
      relayConnectTimeout: const Duration(seconds: 5),
    ),
  );

  final started = await host.start();
  if (!started.accepted) {
    printJson('host-failed', <String, Object?>{
      'message': started.message,
      'error': started.error?.code.name,
    });
    exit(1);
  }

  printJson('host-ready', <String, Object?>{
    'sessionId': host.localPlayerId,
    'hostPlayerId': host.localPlayerId,
    'code': code.toString(),
    'directPort': host.port,
    'relay': relay?.toString(),
    'advertised': advertised.map((endpoint) => endpoint.toString()).toList(),
  });

  final stdinLines = stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  await for (final line in stdinLines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final parts = trimmed.split(RegExp(r'\s+'));
    final command = parts.first;
    try {
      switch (command) {
        case 'approve':
          final requestId = parts.length > 1 ? parts[1] : '';
          if (requestId.isEmpty) {
            printJson('command-result', <String, Object?>{
              'command': command,
              'accepted': false,
              'message': 'Missing request id.',
            });
            break;
          }
          final result = await host.approveJoinRequest(requestId);
          printJson('command-result', <String, Object?>{
            'command': command,
            'requestId': requestId,
            'accepted': result.accepted,
            'message': result.message,
            if (result.error != null) 'errorCode': result.error!.code.name,
          });
        case 'approve-pending':
          final pending = await _pendingRequests(
            rendezvousBase,
            host.localPlayerId,
          );
          if (pending.isEmpty) {
            printJson('command-result', <String, Object?>{
              'command': command,
              'accepted': false,
              'message': 'No pending join request.',
            });
            break;
          }
          final requestId = (pending.first['requestId'] as String?) ?? '';
          final result = await host.approveJoinRequest(requestId);
          printJson('command-result', <String, Object?>{
            'command': command,
            'requestId': requestId,
            'accepted': result.accepted,
            'message': result.message,
            if (result.error != null) 'errorCode': result.error!.code.name,
          });
        case 'host-ready':
          final result = await host.setReady(host.localPlayerId, true);
          printJson('command-result', <String, Object?>{
            'command': command,
            'accepted': result.accepted,
            'message': result.message,
          });
        case 'start':
          final result = await host.startGame(host.localPlayerId);
          printJson('command-result', <String, Object?>{
            'command': command,
            'accepted': result.accepted,
            'message': result.error?.message ?? '',
            if (result.error != null) 'errorCode': result.error!.code.name,
          });
        case 'end-turn':
          final result = await host.submitGameCommand(
            host.localPlayerId,
            const GameCommandRequest.endTurn(),
          );
          printJson('command-result', <String, Object?>{
            'command': command,
            'accepted': result.accepted,
            'message': result.message,
            if (result.error != null) 'errorCode': result.error!.code.name,
          });
        case 'state':
          printJson('host-state', <String, Object?>{
            'running': host.isRunning,
            'lobby': LobbyCodec.toJson(host.lobbyState),
            'game': host.gameState == null
                ? null
                : GameStateCodec.toJson(host.gameState!),
            'pendingRequests': await _pendingRequests(
              rendezvousBase,
              host.localPlayerId,
            ),
          });
        case 'stop':
          await host.dispose();
          printJson('host-stopped', <String, Object?>{});
          return;
        default:
          printJson('command-result', <String, Object?>{
            'command': command,
            'accepted': false,
            'message': 'Unknown command.',
          });
      }
    } catch (error) {
      printJson('command-result', <String, Object?>{
        'command': command,
        'accepted': false,
        'message': '$error',
      });
    }
  }
}

Future<List<Map<String, Object?>>> _pendingRequests(
  Uri baseUrl,
  String sessionId,
) async {
  try {
    return await pendingRequests(baseUrl, sessionId);
  } catch (_) {
    return <Map<String, Object?>>[];
  }
}
