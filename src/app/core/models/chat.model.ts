export interface ChatMessage {
  id: string;
  room_id: string;
  sender_id: string | null;
  username: string;
  message: string;
  is_deleted: boolean;
  created_at: string;
}

export interface TypingPlayer {
  member_id: string;
  room_id: string;
  user_id: string;
  username: string;
  typing_until: string;
}
