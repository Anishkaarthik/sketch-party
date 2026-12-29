import { Injectable } from '@angular/core';
import { SupabaseClient } from '@supabase/supabase-js';

import { SupabaseService } from './supabase.service';
import { AuthService } from './auth.service';

import { Room } from '../models/room.model';
import { Player } from '../models/player.model';
import { RealtimeChannel } from '@supabase/supabase-js';

@Injectable({
  providedIn: 'root'
})
export class RoomService {

  private supabase: SupabaseClient;

  constructor(
    supabaseService: SupabaseService,
    private authService: AuthService
  ) {
    this.supabase = supabaseService.client;
  }

  // Get the current player's nickname
  private async getPlayerName(): Promise<string> {

    const session = await this.authService.getSession();

    if (!session?.user) {
      throw new Error('You must be logged in.');
    }

    const username =
      session.user.user_metadata['display_name'];

    if (typeof username !== 'string' || !username.trim()) {
      throw new Error('Player name not found.');
    }

    return username.trim();
  }

  // Create a multiplayer room
  async createRoom(maxPlayers: number = 12): Promise<string> {

    if (
      !Number.isInteger(maxPlayers) ||
      maxPlayers < 4 ||
      maxPlayers > 12
    ) {
      throw new Error(
        'Maximum players must be between 4 and 12.'
      );
    }

    const username = await this.getPlayerName();

    const { data, error } = await this.supabase.rpc(
      'create_room',
      {
        p_username: username,
        p_max_players: maxPlayers
      }
    );

    if (error) {
      throw new Error(error.message);
    }

    if (typeof data !== 'string' || !data) {
      throw new Error('Room creation failed.');
    }

    return data;
  }

  // Join an existing multiplayer room
  async joinRoom(roomCode: string): Promise<string> {

    const formattedCode = roomCode.trim().toUpperCase();

    if (!/^[A-Z0-9]{6}$/.test(formattedCode)) {
      throw new Error(
        'Please enter a valid six-character room code.'
      );
    }

    const username = await this.getPlayerName();

    const { data, error } = await this.supabase.rpc(
      'join_room',
      {
        p_room_code: formattedCode,
        p_username: username
      }
    );

    if (error) {
      throw new Error(error.message);
    }

    if (typeof data !== 'string' || !data) {
      throw new Error('Unable to join the room.');
    }

    return data;
  }

  // Get room information using its code
async getRoom(roomCode: string): Promise<Room> {

  const { data, error } = await this.supabase
    .from('rooms')
    .select('*')
    .eq('room_code', roomCode.trim().toUpperCase())
    .single();

  if (error) {
    throw new Error(
      'Room not found or access denied.'
    );
  }

  return data as Room;
}


// Get all players belonging to a room
async getPlayers(roomId: string): Promise<Player[]> {

  const { data, error } = await this.supabase
    .from('room_members')
    .select('*')
    .eq('room_id', roomId)
    .order('joined_at', { ascending: true });

  if (error) {
    throw new Error(error.message);
  }

  return data as Player[];
}


// Get current authenticated player's ID
async getCurrentUserId(): Promise<string> {

  const session = await this.authService.getSession();

  if (!session?.user) {
    throw new Error('You must be logged in.');
  }

  return session.user.id;
}


// Update current player's ready status
async setReadyStatus(
  roomId: string,
  isReady: boolean
): Promise<void> {

  const userId = await this.getCurrentUserId();

  const { error } = await this.supabase
    .from('room_members')
    .update({
      is_ready: isReady
    })
    .eq('room_id', roomId)
    .eq('user_id', userId)
    .select('id')
    .single();

  if (error) {
    throw new Error(error.message);
  }
}


// Listen for live player and room updates
subscribeToRoom(
  roomId: string,
  onUpdate: () => void,
  onStatus: (status: string) => void
): RealtimeChannel {

  return this.supabase
    .channel(`lobby-${roomId}`)

    .on(
      'postgres_changes',
      {
        event: 'INSERT',
        schema: 'public',
        table: 'room_members',
        filter: `room_id=eq.${roomId}`
      },
      onUpdate
    )

    .on(
      'postgres_changes',
      {
        event: 'UPDATE',
        schema: 'public',
        table: 'room_members',
        filter: `room_id=eq.${roomId}`
      },
      onUpdate
    )

    .on(
      'postgres_changes',
      {
        event: 'UPDATE',
        schema: 'public',
        table: 'rooms',
        filter: `id=eq.${roomId}`
      },
      onUpdate
    )

    .subscribe((status) => {

      onStatus(status);

      if (status === 'SUBSCRIBED') {
        onUpdate();
      }

    });
}


// Stop listening when leaving the lobby
async unsubscribeFromRoom(
  channel: RealtimeChannel
): Promise<void> {

  await this.supabase.removeChannel(channel);

}

// Track players currently connected to a lobby
subscribeToPresence(
  roomId: string,
  userId: string,
  onSync: (onlineIds: string[]) => void,
  onStatus: (status: string) => void
): RealtimeChannel {

  const channel = this.supabase.channel(
    `presence-${roomId}`
  );

  channel
    .on(
      'presence',
      { event: 'sync' },
      () => {

        const state = channel.presenceState<{
          user_id: string;
        }>();

        const onlineIds = Object.values(state)
          .flat()
          .map(player => player.user_id)
          .filter(id => typeof id === 'string');

        onSync([...new Set(onlineIds)]);

      }
    )
    .subscribe(async (status) => {

      onStatus(status);

      if (status === 'SUBSCRIBED') {

        try {

          const result = await channel.track({
            user_id: userId,
            online_at: new Date().toISOString()
          });

          if (result !== 'ok') {
            onStatus('TRACK_FAILED');
          }

        } catch {

          onStatus('TRACK_FAILED');

        }

      }

    });

  return channel;
}

// Update player connection heartbeat
async updateHeartbeat(roomId: string): Promise<void> {

  const { error } = await this.supabase.rpc(
    'update_heartbeat',
    {
      p_room_id: roomId
    }
  );

  if (error) {
    throw new Error(error.message);
  }
}


// Leave the current multiplayer room
async leaveRoom(roomId: string): Promise<void> {

  const { error } = await this.supabase.rpc(
    'leave_room',
    {
      p_room_id: roomId
    }
  );

  if (error) {
    throw new Error(error.message);
  }
}

// Host moderation controls
async moderatePlayer(
  roomId: string,
  memberId: string,
  action: 'kick' | 'ban' | 'transfer'
): Promise<void> {

  const { error } = await this.supabase.rpc(
    'moderate_player',
    {
      p_room_id: roomId,
      p_member_id: memberId,
      p_action: action
    }
  );

  if (error) {
    throw new Error(error.message);
  }
}


// Retrieve the reason for removal
async getRemovalReason(
  memberId: string
): Promise<string | null> {

  const { data, error } = await this.supabase.rpc(
    'get_removal_reason',
    {
      p_member_id: memberId
    }
  );

  if (error) {
    throw new Error(error.message);
  }

  return data ?? null;
}

}
