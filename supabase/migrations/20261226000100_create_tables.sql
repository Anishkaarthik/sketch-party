BEGIN;

-- ==========================================
-- 1. ROOMS TABLE
-- ==========================================

CREATE TABLE public.rooms (

    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    room_code TEXT NOT NULL UNIQUE
        CHECK (room_code ~ '^[A-Z0-9]{6}$'),

    host_id UUID NOT NULL
        REFERENCES auth.users(id),

    max_players INTEGER NOT NULL DEFAULT 12
        CHECK (max_players BETWEEN 4 AND 12),

    status TEXT NOT NULL DEFAULT 'waiting'
        CHECK (
            status IN (
                'waiting',
                'playing',
                'finished',
                'closed'
            )
        ),

    settings JSONB NOT NULL DEFAULT '{
        "prompts_per_player": 1,
        "drawing_rounds": 3,
        "drawing_time": 180,
        "drawings_per_story": 3,
        "story_time": 300,
        "story_word_limit": 250,
        "voting_time": 180,
        "anonymous_voting": true,
        "category_voting": true,
        "chat_enabled": true,
        "original_reveal": true
    }'::jsonb,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()

);

-- ==========================================
-- 2. ROOM MEMBERS TABLE
-- ==========================================

CREATE TABLE public.room_members (

    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    room_id UUID NOT NULL
        REFERENCES public.rooms(id)
        ON DELETE CASCADE,

    user_id UUID NOT NULL
        REFERENCES auth.users(id)
        ON DELETE CASCADE,

    username TEXT NOT NULL
        CHECK (char_length(trim(username)) BETWEEN 1 AND 24),

    is_ready BOOLEAN NOT NULL DEFAULT FALSE,

    joined_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (room_id, user_id)

);

-- Prevent duplicate nicknames within a room

CREATE UNIQUE INDEX room_member_username_unique
ON public.room_members (
    room_id,
    lower(trim(username))
);

-- ==========================================
-- 3. GAME SESSIONS TABLE
-- ==========================================

CREATE TABLE public.game_sessions (

    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    room_id UUID NOT NULL
        REFERENCES public.rooms(id)
        ON DELETE CASCADE,

    current_phase TEXT NOT NULL DEFAULT 'prompts'
        CHECK (
            current_phase IN (
                'prompts',
                'drawing',
                'story',
                'voting',
                'results',
                'completed',
                'cancelled'
            )
        ),

    current_round INTEGER NOT NULL DEFAULT 1
        CHECK (current_round >= 1),

    settings_snapshot JSONB NOT NULL,

    phase_started_at TIMESTAMPTZ,

    phase_ends_at TIMESTAMPTZ,

    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    ended_at TIMESTAMPTZ

);

-- Only one active game per room

CREATE UNIQUE INDEX one_active_game_per_room
ON public.game_sessions (room_id)
WHERE ended_at IS NULL;

-- ==========================================
-- 4. DATABASE INDEXES
-- ==========================================

CREATE INDEX room_members_user_index
ON public.room_members(user_id);

CREATE INDEX game_sessions_room_index
ON public.game_sessions(room_id);

CREATE INDEX rooms_host_index
ON public.rooms(host_id);

-- ==========================================
-- 5. ENABLE ROW LEVEL SECURITY
-- ==========================================

ALTER TABLE public.rooms
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.room_members
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.game_sessions
ENABLE ROW LEVEL SECURITY;

-- Restrict direct browser access for now

REVOKE ALL ON public.rooms
FROM anon, authenticated;

REVOKE ALL ON public.room_members
FROM anon, authenticated;

REVOKE ALL ON public.game_sessions
FROM anon, authenticated;

COMMIT;
