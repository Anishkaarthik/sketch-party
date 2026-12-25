import { Injectable } from '@angular/core';
import { createClient, SupabaseClient } from '@supabase/supabase-js';
import { environment } from '../../../environments/environment';

@Injectable({
  providedIn: 'root'
})
export class SupabaseService {

  private supabase: SupabaseClient;

  constructor() {
    this.supabase = createClient(
      environment.supabaseUrl,
      environment.supabaseKey
    );
  }

  get client(): SupabaseClient {
    return this.supabase;
  }

 async testConnection(): Promise<void> {
  try {
    const response = await fetch(
      `${environment.supabaseUrl}/auth/v1/health`,
      {
        headers: {
          apikey: environment.supabaseKey
        }
      }
    );

    if (response.ok) {
      console.log('Supabase connection successful!');
    } else {
      console.error(
        'Supabase connection error:',
        response.status,
        await response.text()
      );
    }
  } catch (error) {
    console.error('Connection failed:', error);
  }
}
}
