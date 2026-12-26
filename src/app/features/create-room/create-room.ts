import { Component, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';

import { RoomService } from '../../core/services/room.service';

@Component({
  selector: 'app-create-room',
  standalone: true,
  imports: [FormsModule, RouterLink],
  templateUrl: './create-room.html',
  styleUrl: './create-room.scss'
})
export class CreateRoom {

  maxPlayers = 8;

  loading = signal(false);
  errorMessage = signal('');

  playerOptions = [4, 5, 6, 7, 8, 9, 10, 11, 12];

  constructor(
    private roomService: RoomService,
    private router: Router
  ) {}

  async createRoom(): Promise<void> {

    if (this.loading()) return;

    this.loading.set(true);
    this.errorMessage.set('');

    try {

      const roomCode = await this.roomService.createRoom(
        this.maxPlayers
      );

      await this.router.navigate(['/lobby', roomCode]);

    } catch (error: any) {

      this.errorMessage.set(
        error.message || 'Unable to create room.'
      );

    } finally {

      this.loading.set(false);

    }
  }
}
