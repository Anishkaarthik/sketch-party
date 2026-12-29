import {
  Component,
  OnInit,
  OnDestroy,
  signal,
  computed
} from '@angular/core';

import {
  ActivatedRoute,
  Router,
  RouterLink
} from '@angular/router';
import { RealtimeChannel } from '@supabase/supabase-js';

import { RoomService } from '../../core/services/room.service';
import { Room } from '../../core/models/room.model';
import { Player } from '../../core/models/player.model';

import { Chat } from '../chat/chat';

type ModerationAction = 'kick' | 'ban' | 'transfer';

@Component({
  selector: 'app-lobby',
  standalone: true,
  imports: [RouterLink, Chat],
  templateUrl: './lobby.html',
  styleUrl: './lobby.scss'
})
export class Lobby implements OnInit, OnDestroy {

  room = signal<Room | null>(null);

  players = signal<Player[]>([]);
  onlinePlayers = computed(() => {

  const onlineIds = new Set(this.onlinePlayerIds());

  return this.players().filter(player =>
    onlineIds.has(player.user_id)
  );

});

  currentUserId = signal('');

  loading = signal(true);
  updating = signal(false);
  copied = signal(false);

  errorMessage = signal('');
  connectionStatus = signal('Connecting');

  private channel?: RealtimeChannel;
  private heartbeatTimer?: ReturnType<typeof setInterval>;

leaving = signal(false);

showLeaveDialog = signal(false);

heartbeatError = signal('');

  private presenceChannel?: RealtimeChannel;

onlinePlayerIds = signal<string[]>([]);

presenceReady = signal(false);

presenceError = signal('');

activePlayerMenu = signal<string | null>(null);

selectedPlayer = signal<Player | null>(null);

selectedAction = signal<ModerationAction | null>(null);

moderating = signal(false);

moderationMessage = signal('');

private membershipId: string | null = null;

private handlingRemoval = false;
  private destroyed = false;
  private refreshVersion = 0;


  currentPlayer = computed(() =>
    this.players().find(
      player => player.user_id === this.currentUserId()
    )
  );

  isHost = computed(() =>
    this.room()?.host_id === this.currentUserId()
  );

 readyCount = computed(() =>
  this.onlinePlayers().filter(
    player => player.is_ready
  ).length
);

playersNeeded = computed(() =>
  Math.max(0, 4 - this.onlinePlayers().length)
);

allReady = computed(() =>
  this.presenceReady() &&
  this.onlinePlayers().length >= 4 &&
  this.onlinePlayers().every(
    player => player.is_ready
  )
);
 constructor(
  private route: ActivatedRoute,
  private router: Router,
  private roomService: RoomService
) {}

  async ngOnInit(): Promise<void> {

    const code = this.route.snapshot.paramMap.get('code');

    if (!code) {
      this.errorMessage.set('Invalid room code.');
      this.loading.set(false);
      return;
    }

    try {

      const userId =
        await this.roomService.getCurrentUserId();

      this.currentUserId.set(userId);

      const room =
        await this.roomService.getRoom(code);

      if (this.destroyed) return;

      this.room.set(room);
      this.startHeartbeat(room.id);
      this.presenceChannel =
  this.roomService.subscribeToPresence(

    room.id,

    userId,

    (onlineIds) => {

      if (this.destroyed) return;

      this.onlinePlayerIds.set(onlineIds);

      this.presenceReady.set(
        onlineIds.includes(userId)
      );

      this.presenceError.set('');

    },

    (status) => {

      if (this.destroyed) return;

      if (
        status === 'CHANNEL_ERROR' ||
        status === 'TIMED_OUT' ||
        status === 'CLOSED' ||
        status === 'TRACK_FAILED'
      ) {

        this.presenceReady.set(false);

        this.onlinePlayerIds.set([]);

        this.presenceError.set(
          'Player connection lost. Reconnecting...'
        );

      }

    }

  );

      this.channel = this.roomService.subscribeToRoom(
        room.id,

        () => {
          void this.refreshLobby();
        },

        (status) => {

          if (this.destroyed) return;

          if (status === 'SUBSCRIBED') {
            this.connectionStatus.set('Connected');
          } else if (
            status === 'CHANNEL_ERROR' ||
            status === 'TIMED_OUT' ||
            status === 'CLOSED'
          ) {
            this.connectionStatus.set('Disconnected');
          }
        }
      );

      await this.refreshLobby();

    } catch (error: any) {

      this.errorMessage.set(
        error.message || 'Unable to load lobby.'
      );

    } finally {

      this.loading.set(false);

    }
  }

  async refreshLobby(): Promise<void> {

    const room = this.room();

    if (!room || this.destroyed) return;

    const version = ++this.refreshVersion;

    try {

      const [updatedRoom, players] = await Promise.all([
        this.roomService.getRoom(room.room_code),
        this.roomService.getPlayers(room.id)
      ]);

      if (
        this.destroyed ||
        version !== this.refreshVersion
      ) return;

     this.room.set(updatedRoom);
this.players.set(players);

const myMembership = players.find(
  player => player.user_id === this.currentUserId()
);

if (myMembership) {
  this.membershipId = myMembership.id;
}

this.errorMessage.set('');
    } catch (error: any) {

      if (version !== this.refreshVersion) return;

      this.errorMessage.set(
        error.message || 'Unable to refresh lobby.'
      );

    }
  }

  async toggleReady(): Promise<void> {

    const player = this.currentPlayer();
    const room = this.room();

    if (
      !player ||
      !room ||
      this.isHost() ||
      this.updating() ||
      room.status !== 'waiting'
    ) return;

    this.updating.set(true);
    this.errorMessage.set('');

    try {

      await this.roomService.setReadyStatus(
        room.id,
        !player.is_ready
      );

      await this.refreshLobby();

    } catch (error: any) {

      this.errorMessage.set(
        error.message || 'Unable to update ready status.'
      );

    } finally {

      this.updating.set(false);

    }
  }

  async copyRoomCode(): Promise<void> {

    const code = this.room()?.room_code;

    if (!code) return;

    try {

      await navigator.clipboard.writeText(code);

      this.copied.set(true);

      setTimeout(() => {
        this.copied.set(false);
      }, 2000);

    } catch {

      this.errorMessage.set(
        'Unable to copy. Please copy the code manually.'
      );

    }
  }

  private startHeartbeat(roomId: string): void {

  this.stopHeartbeat();

  void this.sendHeartbeat(roomId);

  this.heartbeatTimer = setInterval(() => {

    void this.sendHeartbeat(roomId);

  }, 15000);
}


private async sendHeartbeat(
  roomId: string
): Promise<void> {

  if (
    this.destroyed ||
    this.leaving() ||
    this.handlingRemoval
  ) return;

  try {

    await this.roomService.updateHeartbeat(roomId);

    this.heartbeatError.set('');

  } catch (error: any) {

    if (this.destroyed || this.leaving()) return;

    const message = error?.message || '';

    if (
      message.includes('You are not a room member') ||
      message.includes('Room unavailable')
    ) {

      await this.handleRemoval();

      return;

    }

    this.heartbeatError.set(
      'Connection interrupted. Retrying...'
    );

    console.error('Heartbeat error:', message);

  }
}

private stopHeartbeat(): void {

  if (this.heartbeatTimer !== undefined) {

    clearInterval(this.heartbeatTimer);

    this.heartbeatTimer = undefined;

  }
}

openLeaveDialog(): void {
  this.showLeaveDialog.set(true);
}


cancelLeave(): void {
  this.showLeaveDialog.set(false);
}


async confirmLeave(): Promise<void> {

  const room = this.room();

  if (!room || this.leaving()) return;

  this.leaving.set(true);
  this.errorMessage.set('');

  try {

    await this.roomService.leaveRoom(room.id);

    this.stopHeartbeat();

    this.showLeaveDialog.set(false);

    await this.router.navigate(
      ['/dashboard'],
      { replaceUrl: true }
    );

  } catch (error: any) {

    this.errorMessage.set(
      error.message || 'Unable to leave room.'
    );

    this.showLeaveDialog.set(false);

  } finally {

    this.leaving.set(false);

  }
}

togglePlayerMenu(playerId: string): void {

  if (!this.isHost()) return;

  if (this.activePlayerMenu() === playerId) {

    this.activePlayerMenu.set(null);

  } else {

    this.activePlayerMenu.set(playerId);

  }
}


openModerationDialog(
  player: Player,
  action: ModerationAction
): void {

  if (!this.isHost()) return;

  if (player.user_id === this.currentUserId()) return;

  this.selectedPlayer.set(player);

  this.selectedAction.set(action);

  this.activePlayerMenu.set(null);

  this.moderationMessage.set('');

}


cancelModeration(): void {

  if (this.moderating()) return;

  this.selectedPlayer.set(null);

  this.selectedAction.set(null);

}


async confirmModeration(): Promise<void> {

  const room = this.room();

  const player = this.selectedPlayer();

  const action = this.selectedAction();

  if (
    !room ||
    !player ||
    !action ||
    !this.isHost() ||
    this.moderating()
  ) return;

  this.moderating.set(true);

  this.errorMessage.set('');

  try {

    await this.roomService.moderatePlayer(
      room.id,
      player.id,
      action
    );

    if (action === 'kick') {

      this.moderationMessage.set(
        `${player.username} was kicked from the room.`
      );

    } else if (action === 'ban') {

      this.moderationMessage.set(
        `${player.username} was banned from the room.`
      );

    } else {

      this.moderationMessage.set(
        `${player.username} is now the host.`
      );

    }

    await this.refreshLobby();

    setTimeout(() => {

      this.moderationMessage.set('');

    }, 4000);

  } catch (error: any) {

    this.errorMessage.set(
      error.message || 'Moderation action failed.'
    );

  } finally {

    this.moderating.set(false);

    this.selectedPlayer.set(null);

    this.selectedAction.set(null);

  }
}

private async handleRemoval(): Promise<void> {

  if (
    this.handlingRemoval ||
    this.leaving() ||
    this.destroyed
  ) return;

  this.handlingRemoval = true;

  this.stopHeartbeat();

  let reason = 'expired';

  try {

    if (this.membershipId) {

      const removalReason =
        await this.roomService.getRemovalReason(
          this.membershipId
        );

      if (removalReason) {
        reason = removalReason;
      }

    }

  } catch (error) {

    console.error(
      'Unable to retrieve removal reason:',
      error
    );

  }

  if (this.destroyed) return;

  await this.router.navigate(
    ['/dashboard'],
    {
      queryParams: {
        reason: reason
      },
      replaceUrl: true
    }
  );
}

  ngOnDestroy(): void {

  this.destroyed = true;

  this.stopHeartbeat();

  if (this.channel) {

    void this.roomService.unsubscribeFromRoom(
      this.channel
    );

  }

  if (this.presenceChannel) {

    void this.roomService.unsubscribeFromRoom(
      this.presenceChannel
    );

  }

}
}
