import re
p = 'lib/infrastructure/networking/lan_host_server.dart'
s = open(p).read()

replacements = [
    ("_diag('connection_rejected', _HostPeer(SocketByteLink(socket)),", "_diag('connection_rejected',"),
    ("_diag('connection_accepted', peer);", "_diag('connection_accepted', peer=peer);"),
    ("_diag('attach_peer', peer);", "_diag('attach_peer', peer=peer);"),
    ("_diag('hello_timeout', peer);", "_diag('hello_timeout', peer=peer);"),
    ("_diag('socket_error', peer);", "_diag('socket_error', peer=peer);"),
    ("_diag('socket_done', peer);", "_diag('socket_done', peer=peer);"),
    ("_diag('stream_listener_attached', peer);", "_diag('stream_listener_attached', peer=peer);"),
    ("_diag('stream_listener_error', peer);", "_diag('stream_listener_error', peer=peer);"),
    ("_diag('handle_peer_called', peer);", "_diag('handle_peer_called', peer=peer);"),
    ("_diag('handle_peer_already_closed', peer);", "_diag('handle_peer_already_closed', peer=peer);"),
    ("_diag('handle_peer_processing', peer, detail: 'removed_from_set');", "_diag('handle_peer_processing', peer=peer, detail='removed_from_set');"),
    ("_diag('handle_peer_link_destroyed', peer);", "_diag('handle_peer_link_destroyed', peer=peer);"),
    ("_diag('handle_peer_complete', peer);", "_diag('handle_peer_complete', peer=peer);"),
    ("_diag('close_peer_called', peer, detail: 'flush=$flush');", "_diag('close_peer_called', peer=peer, detail='flush=$flush');"),
    ("_diag('close_peer_flush_start', peer);", "_diag('close_peer_flush_start', peer=peer);"),
    ("_diag('close_peer_cleanup_start', peer);", "_diag('close_peer_cleanup_start', peer=peer);"),
    ("_diag('close_peer_complete', peer);", "_diag('close_peer_complete', peer=peer);"),
    ("_diag('cleanup_peer_called', peer);", "_diag('cleanup_peer_called', peer=peer);"),
    ("_diag('cleanup_peer_already_cleaned', peer);", "_diag('cleanup_peer_already_cleaned', peer=peer);"),
    ("_diag('cleanup_peer_disposed', peer);", "_diag('cleanup_peer_disposed', peer=peer);"),
    ("_diag('cleanup_peer_removing_player', peer, detail: 'playerId=$playerId');", "_diag('cleanup_peer_removing_player', peer=peer, detail='playerId=$playerId');"),
    ("_diag('cleanup_peer_player_removed', peer, detail: 'playerId=$playerId');", "_diag('cleanup_peer_player_removed', peer=peer, detail='playerId=$playerId');"),
    ("_diag('cleanup_peer_error', peer);", "_diag('cleanup_peer_error', peer=peer);"),
    ("_diag('send_message', peer, detail: 'type=${message.type}');", "_diag('send_message', peer=peer, detail='type=${message.type}');"),
    ("_diag('send_message_skipped', peer, detail: 'closed=${peer.closed} cleaned=${peer.cleaned}');", "_diag('send_message_skipped', peer=peer, detail='closed=${peer.closed} cleaned=${peer.cleaned}');"),
    ("_diag('send_message_queued', peer, detail: 'type=${message.type} bytes=${frame.length}');", "_diag('send_message_queued', peer=peer, detail='type=${message.type} bytes=${frame.length}');"),
    ("_diag('send_message_error', peer, detail: '$error');", "_diag('send_message_error', peer=peer, detail='$error');"),
    ("_diag('broadcast_send_to', peer, detail: 'type=${message.type}');", "_diag('broadcast_send_to', peer=peer, detail='type=${message.type}');"),
    ("_diag('broadcast_skip', peer, detail: 'type=${message.type} auth=${peer.authenticated} closed=${peer.closed} cleaned=${peer.cleaned}');", "_diag('broadcast_skip', peer=peer, detail='type=${message.type} auth=${peer.authenticated} closed=${peer.closed} cleaned=${peer.cleaned}');"),
    ("_diag('data_received', peer, detail: 'bytes=${data.length}');", "_diag('data_received', peer=peer, detail='bytes=${data.length}');"),
    ("_diag('welcome_sent', peer, detail: 'playerId=$playerId');", "_diag('welcome_sent', peer=peer, detail='playerId=$playerId');"),
    ("_diag('hello_processed', peer, state: lobby);", "_diag('hello_processed', peer=peer, state=lobby);"),
    ("_diag('cleanup_peer_not_authenticated', peer, detail: 'auth=${peer.authenticated} playerId=$playerId');", "_diag('cleanup_peer_not_authenticated', peer=peer, detail='auth=${peer.authenticated} playerId=$playerId');"),
    ("_diag('cleanup_peer_player_not_removed', peer, detail: 'playerId=$playerId status=${_session.lobbyState.status}');", "_diag('cleanup_peer_player_not_removed', peer=peer, detail='playerId=$playerId status=${_session.lobbyState.status}');"),
    ("_diag('emit_lobby_updated_start', null, detail: 'playerCount=${_session.lobbyState.playerCount}');", "_diag('emit_lobby_updated_start', detail='playerCount=${_session.lobbyState.playerCount}');"),
    ("_diag('emit_lobby_updated_start', null, detail: 'playerCount=${state.playerCount}');", "_diag('emit_lobby_updated_start', detail='playerCount=${state.playerCount}');"),
    ("_diag('emit_lobby_updated_event_added', null, detail: 'playerCount=${state.playerCount}');", "_diag('emit_lobby_updated_event_added', detail='playerCount=${state.playerCount}');"),
    ("_diag('emit_lobby_updated_complete', null, detail: 'playerCount=${state.playerCount}');", "_diag('emit_lobby_updated_complete', detail='playerCount=${state.playerCount}');"),
    ("_diag('broadcast_start', null, detail: 'type=${message.type} peers=${peers.length}');", "_diag('broadcast_start', detail='type=${message.type} peers=${peers.length}');"),
]

for old, new in replacements:
    if old in s:
        s = s.replace(old, new)
    else:
        print(f"WARNING: not found: {old}")

# Fix remaining _diag calls that use peer (positional) with null
# Handle the connection_rejected case
s = s.replace("_diag('connection_rejected',", "_diag('connection_rejected',")

open(p, 'w').write(s)
print("done")
"