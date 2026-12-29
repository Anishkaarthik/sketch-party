import {
  Component,
  OnInit,
  signal
} from '@angular/core';

import {
  Router,
  RouterLink,
  ActivatedRoute
} from '@angular/router';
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
  private router: Router,
  private route: ActivatedRoute
) {}

  async ngOnInit(): Promise<void> {

    const reason = this.route.snapshot.queryParamMap.get('reason');

if (reason === 'kick') {

  this.roomNotification.set(
    'You were kicked from the room by the host.'
  );

} else if (reason === 'ban') {

  this.roomNotification.set(
    'You have been banned from that room.'
  );

} else if (reason === 'expired') {

  this.roomNotification.set(
    'Your previous room membership expired.'
  );

}

if (reason) {

  void this.router.navigate([], {
    relativeTo: this.route,
    queryParams: { reason: null },
    queryParamsHandling: 'merge',
    replaceUrl: true
  });

}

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

  roomNotification = signal('');
}
