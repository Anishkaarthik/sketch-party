
import { Component, ChangeDetectorRef } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { AuthService } from './core/services/auth.service';

type AuthMode = 'welcome' | 'login' | 'register';

@Component({
  selector: 'app-root',
  standalone: true,
  imports: [FormsModule],
  templateUrl: './app.html',
  styleUrl: './app.scss'
})
export class App {
  mode: AuthMode = 'welcome';

  nickname = '';
  email = '';
  password = '';

  loading = false;
  message = '';
  errorMessage = '';

  constructor(
  private authService: AuthService,
  private cdr: ChangeDetectorRef
) {}

  setMode(mode: AuthMode): void {
    this.mode = mode;
    this.message = '';
    this.errorMessage = '';
  }

  async guestLogin(): Promise<void> {
    if (!this.nickname.trim()) {
      this.errorMessage = 'Please enter a nickname.';
      return;
    }

    this.loading = true;
    this.message = '';
    this.errorMessage = '';

    try {
      await this.authService.guestLogin(this.nickname.trim());
      this.message = `Welcome, ${this.nickname.trim()}! Guest login successful.`;
    } catch (error: any) {
      this.errorMessage = error.message || 'Guest login failed.';
    } finally {
  this.loading = false;
  this.cdr.markForCheck();
}
  }

  async register(): Promise<void> {
    if (!this.nickname.trim() || !this.email.trim() || !this.password) {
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

      this.message = result.session
        ? 'Account created and logged in successfully!'
        : 'Account created! Check your email to confirm your account.';
    } catch (error: any) {
      this.errorMessage = error.message || 'Registration failed.';
    } finally {
  this.loading = false;
  this.cdr.markForCheck();
}
  }

  async login(): Promise<void> {
    if (!this.email.trim() || !this.password) {
      this.errorMessage = 'Please enter your email and password.';
      return;
    }

    this.loading = true;
    this.message = '';
    this.errorMessage = '';

    try {
      await this.authService.login(this.email.trim(), this.password);
      this.message = 'Login successful!';
    } catch (error: any) {
      this.errorMessage = error.message || 'Login failed.';
    } finally {
  this.loading = false;
  this.cdr.markForCheck();
}
  }
}
