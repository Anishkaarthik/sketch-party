
import { Injectable } from '@angular/core';
import {
  AuthChangeEvent,
  Session,
  SupabaseClient
} from '@supabase/supabase-js';

import { SupabaseService } from './supabase.service';

@Injectable({
  providedIn: 'root'
})
export class AuthService {

  private supabase: SupabaseClient;

  constructor(supabaseService: SupabaseService) {
    this.supabase = supabaseService.client;
  }

  // Guest login using a nickname
  async guestLogin(nickname: string) {
    const { data, error } =
      await this.supabase.auth.signInAnonymously({
        options: {
          data: {
            display_name: nickname
          }
        }
      });

    if (error) {
      throw error;
    }

    return data;
  }

  // Register a new account
  async register(
    nickname: string,
    email: string,
    password: string
  ) {
    const { data, error } =
      await this.supabase.auth.signUp({
        email,
        password,
        options: {
          data: {
            display_name: nickname
          }
        }
      });

    if (error) {
      throw error;
    }

    return data;
  }

  // Login with an existing account
  async login(email: string, password: string) {
    const { data, error } =
      await this.supabase.auth.signInWithPassword({
        email,
        password
      });

    if (error) {
      throw error;
    }

    return data;
  }

  // Logout
  async logout() {
    const { error } = await this.supabase.auth.signOut();

    if (error) {
      throw error;
    }
  }

  // Get the current session
  async getSession() {
    const { data, error } =
      await this.supabase.auth.getSession();

    if (error) {
      throw error;
    }

    return data.session;
  }

  // Listen for login/logout/session changes
  onAuthStateChange(
    callback: (event: AuthChangeEvent, session: Session | null) => void
  ) {
    return this.supabase.auth.onAuthStateChange(callback);
  }
}
