import { Injectable } from '@angular/core';

import {
  SupabaseClient,
  RealtimeChannel
} from '@supabase/supabase-js';

import { SupabaseService } from './supabase.service';

import {
  ChatMessage,
  TypingPlayer
} from '../models/chat.model';

@Injectable({
  providedIn: 'root'
})
export class ChatService {

  private supabase: SupabaseClient;

  constructor(supabaseService: SupabaseService) {
    this.supabase = supabaseService.client;
  }

  // Retrieve latest 100 messages

  async getMessages(
    roomId: string
  ): Promise<ChatMessage[]> {

    const { data, error } = await this.supabase
      .from('chat_messages')
      .select('*')
      .eq('room_id', roomId)
      .order('created_at', { ascending: false })
      .order('id', { ascending: false })
      .limit(100);

    if (error) {
      throw new Error(error.message);
    }

    return (data as ChatMessage[]).reverse();
  }

  // Send a message

  async sendMessage(
    roomId: string,
    message: string
  ): Promise<void> {

    const { error } = await this.supabase.rpc(
      'send_chat_message',
      {
        p_room_id: roomId,
        p_message: message.trim()
      }
    );

    if (error) {
      throw new Error(error.message);
    }
  }

  // Retrieve typing players

  async getTypingPlayers(
    roomId: string
  ): Promise<TypingPlayer[]> {

    const { data, error } = await this.supabase
      .from('chat_typing')
      .select('*')
      .eq('room_id', roomId);

    if (error) {
      throw new Error(error.message);
    }

    return data as TypingPlayer[];
  }

  // Update typing indicator

  async setTyping(
    roomId: string,
    typing: boolean
  ): Promise<void> {

    const { error } = await this.supabase.rpc(
      'set_chat_typing',
      {
        p_room_id: roomId,
        p_typing: typing
      }
    );

    if (error) {
      throw new Error(error.message);
    }
  }

  // Remove a message

  async deleteMessage(
    roomId: string,
    messageId: string
  ): Promise<void> {

    const { error } = await this.supabase.rpc(
      'delete_chat_message',
      {
        p_room_id: roomId,
        p_message_id: messageId
      }
    );

    if (error) {
      throw new Error(error.message);
    }
  }

  // Listen for realtime chat events

  subscribeToChat(
    roomId: string,
    onMessage: (message: ChatMessage) => void,
    onTyping: (player: TypingPlayer) => void,
    onStatus: (status: string) => void
  ): RealtimeChannel {

    return this.supabase
      .channel(`chat-${roomId}`)

      .on(
        'postgres_changes',
        {
          event: 'INSERT',
          schema: 'public',
          table: 'chat_messages',
          filter: `room_id=eq.${roomId}`
        },
        payload => {
          onMessage(payload.new as ChatMessage);
        }
      )

      .on(
        'postgres_changes',
        {
          event: 'UPDATE',
          schema: 'public',
          table: 'chat_messages',
          filter: `room_id=eq.${roomId}`
        },
        payload => {
          onMessage(payload.new as ChatMessage);
        }
      )

      .on(
        'postgres_changes',
        {
          event: 'INSERT',
          schema: 'public',
          table: 'chat_typing',
          filter: `room_id=eq.${roomId}`
        },
        payload => {
          onTyping(payload.new as TypingPlayer);
        }
      )

      .on(
        'postgres_changes',
        {
          event: 'UPDATE',
          schema: 'public',
          table: 'chat_typing',
          filter: `room_id=eq.${roomId}`
        },
        payload => {
          onTyping(payload.new as TypingPlayer);
        }
      )

      .subscribe(status => {
        onStatus(status);
      });
  }

  async unsubscribe(
    channel: RealtimeChannel
  ): Promise<void> {

    await this.supabase.removeChannel(channel);
  }
}
