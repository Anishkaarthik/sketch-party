import { Component, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';

import { RoomService } from '../../core/services/room.service';

@Component({
  selector: 'app-join-room',
  standalone: true,
  imports: [FormsModule, RouterLink],
  templateUrl: './join-room.html',
  styleUrl: './join-room.scss'
})
export class JoinRoom {

  roomCode = '';

  loading = signal(false);
  errorMessage = signal('');

  constructor(
    private roomService: RoomService,
    private router: Router
  ) {}

  formatRoomCode(): void {
    this.roomCode = this.roomCode
      .toUpperCase()
      .replace(/[^A-Z0-9]/g, '')
      .slice(0, 6);

    this.errorMessage.set('');
  }

  async joinRoom(): Promise<void> {

    if (this.loading()) return;

    if (this.roomCode.length !== 6) {
      this.errorMessage.set(
        'Please enter a valid six-character room code.'
      );
      return;
    }

    this.loading.set(true);
    this.errorMessage.set('');

    try {

      const code = await this.roomService.joinRoom(
        this.roomCode
      );

      await this.router.navigate(['/lobby', code]);

    } catch (error: any) {

      this.errorMessage.set(
        error.message || 'Unable to join room.'
      );

    } finally {

      this.loading.set(false);

    }
  }
}
