import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/http_multiplayer_session_factory.dart';

import 'acceptance_common.dart';

Map<String, Object?> summarizeLobby(LobbyState? state) {
  if (state == null) return <String, Object?>{'present': false};
  return <String, Object?>{
    'present': true,
    'lobbyId': state.lobbyId,
    'hostId': state.hostId,
    'status': state.status.name,
    'playerCount': state.playerCount,
    'canStart': state.canStart,
    'players': <Map<String, Object?>>[
      for (final p in state.players)
        <String, Object?>{
          'playerId': p.playerId,
          'displayName': p.displayName,
          'factionId': p.factionId?.name,
          'ready': p.ready,
        },
    ],
  };
}

Map<String, Object?> summarizeGame(GameState? state) {
  if (state == null) return <String, Object?>{'present': false};
  final domains = <Map<String, Object?>>[];
  for (final player in state.players) {
    final domain = state.domainOf(player.id);
    domains.add(<String, Object?>{
      'playerId': player.id,
      'settlements': <Map<String, Object?>>[
        for (final s in domain.settlements)
          <String, Object?>{
            'id': s.id,
            'name': s.name,
            'buildings': <String, int>{
              for (final b in s.buildings) b.type.name: b.level,
            },
          },
      ],
    });
  }
  return <String, Object?>{
    'present': true,
    'round': state.round,
    'activePlayerId': state.activePlayerId,
    'playerCount': state.playerCount,
    'domains': domains,
  };
}

String lobbyKey(LobbyState? s) =>
    s == null ? 'null' : jsonEncode(summarizeLobby(s));
String gameKey(GameState? s) =>
    s == null ? 'null' : jsonEncode(summarizeGame(s));

Future<void> main(List<String> args) async {
  final rendezvousHost = Platform.environment['RENDEZVOUS_HOST'] ?? '127.0.0.1';
  final rendezvousPort = int.parse(
    Platform.environment['RENDEZVOUS_PORT'] ?? '8080',
  );
  final relayPortRaw = Platform.environment['RELAY_PORT'] ?? '';
  final relayPort = relayPortRaw.isEmpty ? null : int.parse(relayPortRaw);
  final directPort = int.parse(Platform.environment['DIRECT_PORT'] ?? '0');
  final inviteTtlSec = int.parse(
    Platform.environment['INVITE_TTL_SEC'] ?? '300',
  );
  final forceRelay =
      (Platform.environment['FORCE_RELAY'] ?? 'true').toLowerCase() == 'true';
  final inviteCodeText = Platform.environment['INVITE_CODE'] ?? '';
  final invitationCode = inviteCodeText.isEmpty
      ? InvitationCode.generate()
      : InvitationCode.parse(inviteCodeText);

  final lobbyConfig = LobbyCreationConfig(
    lobbyId: Platform.environment['LOBBY_ID'] ?? 'acceptance-lobby',
    hostId: Platform.environment['HOST_ID'] ?? 'host-1',
    hostDisplayName: Platform.environment['HOST_NAME'] ?? 'Host',
    hostFactionId: FactionId.houseElarion,
    maxPlayers: 4,
    difficulty: GameDifficulty.easy,
    seed: 2026,
  );

  final hostConfig = OnlineHostConfig(
    lobby: lobbyConfig,
    invitationCode: invitationCode,
    rendezvous: ServiceEndpoint(rendezvousHost, rendezvousPort),
    relay: relayPort == null ? null : ServiceEndpoint('127.0.0.1', relayPort),
    directPort: directPort,
    invitationTtl: Duration(seconds: inviteTtlSec),
    // Force the guest through the relay by advertising an unreachable direct
    // endpoint while the real listener still exists for fallback checks.
    advertisedDirectEndpoints: forceRelay
        ? const <DirectEndpoint>[DirectEndpoint('127.0.0.1', 1)]
        : const <DirectEndpoint>[],
  );

  final factory = HttpOnlineMultiplayerSessionFactory(
    rendezvousBaseUrl: 'http://$rendezvousHost:$rendezvousPort',
  );
  final host = factory.createHost(hostConfig);

  host.onlineUpdates.listen((snapshot) {
    emit(<String, Object?>{
      'event': 'online_update',
      'at': stamp(),
      'pendingRequestIds': snapshot.pendingRequests
          .map((r) => r.requestId)
          .toList(),
      'pendingDisplayNames': snapshot.pendingRequests
          .map((r) => r.displayName)
          .toList(),
      'approvedOutstanding': snapshot.approvedOutstanding,
      'rendezvousConnected': snapshot.rendezvousConnected,
      'expired': snapshot.expired,
      'hostIdentityFingerprint': snapshot.hostIdentityFingerprint,
      'relayEndpoint': snapshot.relayEndpoint?.toString(),
      'statusMessage': snapshot.statusMessage,
      'errorMessage': snapshot.errorMessage,
    });
  });

  host.events.listen((event) {
    final map = <String, Object?>{
      'event': 'host_event',
      'at': stamp(),
      'type': event.runtimeType.toString(),
    };
    switch (event) {
      case LobbyUpdatedEvent(lobbyState: final lobby):
        map['lobby'] = summarizeLobby(lobby);
      case GameStartedEvent(lobbyState: final lobby, gameState: final game):
        map['lobby'] = summarizeLobby(lobby);
        map['game'] = summarizeGame(game);
      case GameUpdatedEvent(gameState: final game):
        map['game'] = summarizeGame(game);
      case MultiplayerErrorEvent(error: final error):
        map['error'] = <String, Object?>{
          'code': error.code.name,
          'message': error.message,
        };
      case SessionEndedEvent(message: final msg):
        map['message'] = msg;
      default:
        break;
    }
    emit(map);
  });

  final started = await host.start();
  emit(<String, Object?>{
    'event': 'host_start_result',
    'at': stamp(),
    'pid': pid,
    'accepted': started.accepted,
    'message': started.message,
    'error': started.error?.code.name,
    'invitationCode': invitationCode.formatted,
    'port': host.port,
    'addresses': host.addresses,
    'localPlayerId': host.localPlayerId,
    'forceRelay': forceRelay,
    'relayConfiguredPort': relayPort,
    'onlineSnapshot': <String, Object?>{
      'rendezvousConnected': host.onlineSnapshot.rendezvousConnected,
      'fingerprint': host.onlineSnapshot.hostIdentityFingerprint,
      'relayEndpoint': host.onlineSnapshot.relayEndpoint?.toString(),
      'pendingRequestIds': host.onlineSnapshot.pendingRequests
          .map((r) => r.requestId)
          .toList(),
    },
  });
  if (!started.accepted) {
    await host.dispose();
    exitCode = 2;
    return;
  }

  var lastLobbyKey = lobbyKey(host.lobbyState);
  var lastGameKey = gameKey(host.gameState);
  final poll = Timer.periodic(const Duration(milliseconds: 100), (_) {
    final keyL = lobbyKey(host.lobbyState);
    if (keyL != lastLobbyKey) {
      lastLobbyKey = keyL;
      emit(<String, Object?>{
        'event': 'host_state',
        'at': stamp(),
        'lobby': summarizeLobby(host.lobbyState),
        'game': summarizeGame(host.gameState),
      });
    }
    final keyG = gameKey(host.gameState);
    if (keyG != lastGameKey) {
      lastGameKey = keyG;
      emit(<String, Object?>{
        'event': 'host_state',
        'at': stamp(),
        'lobby': summarizeLobby(host.lobbyState),
        'game': summarizeGame(host.gameState),
      });
    }
  });

  await readCommands((line) async {
    final parts = line.split(' ');
    final command = parts.first;
    switch (command) {
      case 'approve':
        final requestId = parts.length > 1 ? parts[1] : '';
        final result = await host.approveJoinRequest(requestId);
        emit(<String, Object?>{
          'event': 'host_approve_result',
          'at': stamp(),
          'requestId': requestId,
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'reject':
        final requestId = parts.length > 1 ? parts[1] : '';
        final result = await host.rejectJoinRequest(requestId);
        emit(<String, Object?>{
          'event': 'host_reject_result',
          'at': stamp(),
          'requestId': requestId,
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'ready':
        final result = await host.setReady(host.localPlayerId, true);
        emit(<String, Object?>{
          'event': 'host_command_result',
          'at': stamp(),
          'command': 'ready',
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'assign':
        final faction = FactionId.values.firstWhere((f) => f.name == parts[1]);
        final result = await host.assignFaction(host.localPlayerId, faction);
        emit(<String, Object?>{
          'event': 'host_command_result',
          'at': stamp(),
          'command': 'assign',
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'start_game':
        final result = await host.startGame(host.localPlayerId);
        emit(<String, Object?>{
          'event': 'host_start_game_result',
          'at': stamp(),
          'accepted': result.accepted,
          'error': result.error?.code.name,
          'errorMessage': result.error?.message,
          'game': summarizeGame(result.gameState),
        });
      case 'end_turn':
        final result = await host.submitGameCommand(
          host.localPlayerId,
          const GameCommandRequest.endTurn(),
        );
        emit(<String, Object?>{
          'event': 'host_command_result',
          'at': stamp(),
          'command': 'end_turn',
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'state':
        emit(<String, Object?>{
          'event': 'host_state_snapshot',
          'at': stamp(),
          'lobby': summarizeLobby(host.lobbyState),
          'game': summarizeGame(host.gameState),
          'online': <String, Object?>{
            'pendingRequestIds': host.onlineSnapshot.pendingRequests
                .map((r) => r.requestId)
                .toList(),
          },
        });
      case 'close':
        final result = await host.closeLobby(host.localPlayerId);
        emit(<String, Object?>{
          'event': 'host_close_result',
          'at': stamp(),
          'accepted': result.accepted,
          'message': result.message,
        });
      case 'dispose':
        poll.cancel();
        await host.dispose();
        emit(<String, Object?>{'event': 'host_disposed', 'at': stamp()});
      default:
        emit(<String, Object?>{
          'event': 'unknown_command',
          'command': line,
          'at': stamp(),
        });
    }
  });

  poll.cancel();
  await host.dispose();
}
