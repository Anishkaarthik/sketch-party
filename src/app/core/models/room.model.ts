export interface RoomSettings {
  prompts_per_player: number;
  drawing_rounds: number;
  drawing_time: number;
  drawings_per_story: number;
  story_time: number;
  story_word_limit: number;
  voting_time: number;
  anonymous_voting: boolean;
  category_voting: boolean;
  chat_enabled: boolean;
  original_reveal: boolean;
}

export interface Room {
  id: string;
  room_code: string;
  host_id: string | null;
  membership_version: number;
  max_players: number;

  status:
    | 'waiting'
    | 'playing'
    | 'finished'
    | 'closed';

  settings: RoomSettings;

  created_at: string;
  empty_since: string | null;
  closed_at: string | null;
}
