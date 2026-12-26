import {
  Component,
  OnInit,
  signal
} from '@angular/core';

import { Router, RouterLink } from '@angular/router';
import { AuthService } from '../../core/services/auth.service';

@Component({
  selector: 'app-dashboard',
  standalone: true,
  imports: [RouterLink],
  templateUrl: './dashboard.html',
  styleUrl: './dashboard.scss'
})
export class Dashboard implements OnInit {

  playerName = signal('Player');
  isGuest = signal(false);
  errorMessage = signal('');

  constructor(
    private authService: AuthService,
    private router: Router
  ) {}

  async ngOnInit(): Promise<void> {
    try {
      const session = await this.authService.getSession();

      if (session?.user) {
        this.playerName.set(
          session.user.user_metadata['display_name'] || 'Player'
        );

        this.isGuest.set(
          session.user.is_anonymous ?? false
        );
      }
    } catch {
      this.errorMessage.set('Unable to load player details.');
    }
  }

  async logout(): Promise<void> {
    try {
      await this.authService.logout();
      await this.router.navigate(['/']);
    } catch {
      this.errorMessage.set('Logout failed. Please try again.');
    }
  }
}
