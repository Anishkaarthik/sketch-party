import {
  Component,
  OnInit,
  OnDestroy,
  Input,
  signal,
  computed,
  ViewChild,
  ElementRef
} from '@angular/core';

import { FormsModule } from '@angular/forms';
import { DatePipe } from '@angular/common';

import { RealtimeChannel } from '@supabase/supabase-js';

import { ChatService } from '../../core/services/chat.service';

import {
  ChatMessage,
  TypingPlayer
} from '../../core/models/chat.model';

@Component({
  selector: 'app-chat',
  standalone: true,
  imports: [FormsModule, DatePipe],
  templateUrl: './chat.html',
  styleUrl: './chat.scss'
})
export class Chat implements OnInit, OnDestroy {

  @Input({ required: true }) roomId!: string;

  @Input({ required: true }) userId!: string;

  @Input() isHost = false;

  @Input() chatEnabled = true;

  @ViewChild('messageContainer')
  messageContainer?: ElementRef<HTMLDivElement>;

  messages = signal<ChatMessage[]>([]);

  typingPlayers = signal<TypingPlayer[]>([]);

  currentTime = signal(Date.now());

  connected = signal(false);

  sending = signal(false);

  errorMessage = signal('');

  messageText = '';

  private channel?: RealtimeChannel;

  private clock?: ReturnType<typeof setInterval>;

  private lastTypingTime = 0;

  private destroyed = false;

  private historyVersion = 0;

  activeTypers = computed(() =>

    this.typingPlayers().filter(player =>

      player.user_id !== this.userId &&

      new Date(player.typing_until).getTime()
        > this.currentTime()

    )

  );

  constructor(private chatService: ChatService) {}

  ngOnInit(): void {

    this.clock = setInterval(() => {

      this.currentTime.set(Date.now());

    }, 1000);

    this.channel = this.chatService.subscribeToChat(

      this.roomId,

      message => {
        this.receiveMessage(message);
      },

      player => {
        this.receiveTyping(player);
      },

      status => {

        if (this.destroyed) return;

        this.connected.set(status === 'SUBSCRIBED');

        if (status === 'SUBSCRIBED') {
          void this.loadHistory();
        }
      }
    );

    void this.loadHistory();
  }

  async loadHistory(): Promise<void> {

    const version = ++this.historyVersion;

    try {

      const [messages, typing] = await Promise.all([

        this.chatService.getMessages(this.roomId),

        this.chatService.getTypingPlayers(this.roomId)

      ]);

      if (
        this.destroyed ||
        version !== this.historyVersion
      ) return;

      const merged = new Map<string, ChatMessage>();

      for (const message of messages) {
        merged.set(message.id, message);
      }

      for (const message of this.messages()) {

        const existing = merged.get(message.id);

        if (!existing || message.is_deleted) {
          merged.set(message.id, message);
        }
      }

      this.messages.set(
        [...merged.values()]
          .sort((a, b) =>
            a.created_at.localeCompare(b.created_at)
          )
          .slice(-100)
      );

      this.typingPlayers.set(typing);

      this.scrollToBottom();

    } catch (error: any) {

      this.errorMessage.set(
        error.message || 'Unable to load chat.'
      );

    }
  }

  receiveMessage(message: ChatMessage): void {

    if (this.destroyed) return;

    const existing = this.messages().find(
      item => item.id === message.id
    );

    const updated = this.messages().filter(
      item => item.id !== message.id
    );

    this.messages.set(
      [...updated, message]
        .sort((a, b) =>
          a.created_at.localeCompare(b.created_at)
        )
        .slice(-100)
    );

    if (!existing) {
      this.scrollToBottom();
    }
  }

  receiveTyping(player: TypingPlayer): void {

    if (this.destroyed) return;

    this.typingPlayers.update(players => [

      ...players.filter(
        item => item.member_id !== player.member_id
      ),

      player

    ]);
  }

  onTyping(): void {

    if (!this.chatEnabled) return;

    const now = Date.now();

    if (!this.messageText.trim()) {

      if (this.lastTypingTime > 0) {

        this.lastTypingTime = 0;

        void this.chatService
          .setTyping(this.roomId, false)
          .catch(() => {});
      }

      return;
    }

    if (now - this.lastTypingTime < 2000) return;

    this.lastTypingTime = now;

    void this.chatService
      .setTyping(this.roomId, true)
      .catch(() => {});
  }

  async sendMessage(): Promise<void> {

    const text = this.messageText.trim();

    if (
      !text ||
      this.sending() ||
      !this.chatEnabled
    ) return;

    this.sending.set(true);

    this.errorMessage.set('');

    try {

      await this.chatService.sendMessage(
        this.roomId,
        text
      );

      this.messageText = '';

      this.lastTypingTime = 0;

      if (!this.connected()) {
        await this.loadHistory();
      }

    } catch (error: any) {

      this.errorMessage.set(
        error.message || 'Unable to send message.'
      );

    } finally {

      this.sending.set(false);

    }
  }

  async removeMessage(
    message: ChatMessage
  ): Promise<void> {

    if (!this.isHost || message.is_deleted) return;

    if (!window.confirm('Remove this message?')) return;

    try {

      await this.chatService.deleteMessage(
        this.roomId,
        message.id
      );

      this.receiveMessage({
        ...message,
        message: 'Message removed by host',
        is_deleted: true
      });

    } catch (error: any) {

      this.errorMessage.set(
        error.message || 'Unable to remove message.'
      );

    }
  }

  private scrollToBottom(): void {

    setTimeout(() => {

      const container =
        this.messageContainer?.nativeElement;

      if (container) {
        container.scrollTop = container.scrollHeight;
      }

    }, 0);
  }

  ngOnDestroy(): void {

    this.destroyed = true;

    clearInterval(this.clock);

    if (this.channel) {

      void this.chatService.unsubscribe(
        this.channel
      );
    }
  }
}
