import { Component, ChangeDetectorRef } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { AuthService } from '../../core/services/auth.service';

type AuthMode = 'welcome' | 'login' | 'register';

@Component({
  selector: 'app-auth',
  standalone: true,
  imports: [FormsModule],
  templateUrl: './auth.html',
  styleUrl: './auth.scss'
})
export class Auth {

  mode: AuthMode = 'welcome';

  nickname = '';
  email = '';
  password = '';

  loading = false;
  message = '';
  errorMessage = '';

  constructor(
    private authService: AuthService,
    private router: Router,
    private cdr: ChangeDetectorRef
  ) {}

  setMode(mode: AuthMode): void {
    this.mode = mode;
    this.message = '';
    this.errorMessage = '';
  }

  async guestLogin(): Promise<void> {
    if (this.loading) return;

    if (!this.nickname.trim()) {
      this.errorMessage = 'Please enter a nickname.';
      return;
    }

    this.loading = true;
    this.errorMessage = '';

    try {
      await this.authService.guestLogin(
        this.nickname.trim()
      );

      await this.router.navigate(['/dashboard']);

    } catch (error: any) {
      this.errorMessage = error.message || 'Guest login failed.';
    } finally {
      this.loading = false;
      this.cdr.markForCheck();
    }
  }

  async register(): Promise<void> {
    if (this.loading) return;

    if (!this.nickname.trim() ||
        !this.email.trim() ||
        !this.password) {
      this.errorMessage = 'Please fill in all fields.';
      return;
    }

    this.loading = true;
    this.message = '';
    this.errorMessage = '';

    try {
      const result = await this.authService.register(
        this.nickname.trim(),
        this.email.trim(),
        this.password
      );

      if (result.session) {
        await this.router.navigate(['/dashboard']);
      } else {
        this.message =
          'Account created! Check your email to confirm.';
      }

    } catch (error: any) {
      this.errorMessage = error.message || 'Registration failed.';
    } finally {
      this.loading = false;
      this.cdr.markForCheck();
    }
  }

  async login(): Promise<void> {
    if (this.loading) return;

    if (!this.email.trim() || !this.password) {
      this.errorMessage = 'Please enter your email and password.';
      return;
    }

    this.loading = true;
    this.errorMessage = '';

    try {
      await this.authService.login(
        this.email.trim(),
        this.password
      );

      await this.router.navigate(['/dashboard']);

    } catch (error: any) {
      this.errorMessage = error.message || 'Login failed.';
    } finally {
      this.loading = false;
      this.cdr.markForCheck();
    }
  }
}
