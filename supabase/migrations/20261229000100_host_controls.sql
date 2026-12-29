BEGIN;

-- ==========================================
-- 1. ROOM BANS
-- ==========================================

CREATE TABLE IF NOT EXISTS private.room_bans (

    room_id UUID NOT NULL
        REFERENCES public.rooms(id)
        ON DELETE CASCADE,

    user_id UUID NOT NULL
        REFERENCES auth.users(id)
        ON DELETE CASCADE,

    banned_by UUID
        REFERENCES auth.users(id)
        ON DELETE SET NULL,

    banned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (room_id, user_id)

);

ALTER TABLE private.room_bans
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.room_bans
FROM PUBLIC, anon, authenticated;


-- ==========================================
-- 2. MODERATION RECORDS
-- ==========================================

CREATE TABLE IF NOT EXISTS private.room_removals (

    member_id UUID PRIMARY KEY,

    room_id UUID NOT NULL
        REFERENCES public.rooms(id)
        ON DELETE CASCADE,

    user_id UUID NOT NULL
        REFERENCES auth.users(id)
        ON DELETE CASCADE,

    removal_type TEXT NOT NULL
        CHECK (removal_type IN ('kick', 'ban')),

    removed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()

);

ALTER TABLE private.room_removals
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.room_removals
FROM PUBLIC, anon, authenticated;


-- ==========================================
-- 3. PREVENT BANNED PLAYERS FROM REJOINING
-- ==========================================

CREATE OR REPLACE FUNCTION private.check_room_ban()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN

    IF EXISTS (
        SELECT 1
        FROM private.room_bans
        WHERE room_id = NEW.room_id
        AND user_id = NEW.user_id
    ) THEN

        RAISE EXCEPTION
            'You have been banned from this room.';

    END IF;

    RETURN NEW;

END;
$$;

REVOKE ALL ON FUNCTION private.check_room_ban()
FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS check_room_ban_trigger
ON public.room_members;

CREATE TRIGGER check_room_ban_trigger
BEFORE INSERT ON public.room_members
FOR EACH ROW
EXECUTE FUNCTION private.check_room_ban();


-- ==========================================
-- 4. KICK, BAN AND TRANSFER HOST
-- ==========================================

CREATE OR REPLACE FUNCTION public.moderate_player(
    p_room_id UUID,
    p_member_id UUID,
    p_action TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_actor UUID;
    v_room public.rooms%ROWTYPE;
    v_target public.room_members%ROWTYPE;

BEGIN

    v_actor := auth.uid();

    -- Verify authentication

    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    -- Validate requested action

    IF p_action IS NULL
       OR p_action NOT IN ('kick', 'ban', 'transfer')
    THEN
        RAISE EXCEPTION 'Invalid moderation action.';
    END IF;

    -- Lock the room during moderation

    SELECT *
    INTO v_room
    FROM public.rooms
    WHERE id = p_room_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Room not found.';
    END IF;

    -- Verify host ownership

    IF v_room.host_id IS DISTINCT FROM v_actor THEN
        RAISE EXCEPTION
            'Only the host can manage players.';
    END IF;

    -- Only allow moderation in waiting lobby

    IF v_room.status <> 'waiting' THEN
        RAISE EXCEPTION
            'Moderation is unavailable during gameplay.';
    END IF;

    -- Find target membership

    SELECT *
    INTO v_target
    FROM public.room_members
    WHERE id = p_member_id
    AND room_id = p_room_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Player is no longer in this room.';
    END IF;

    -- Prevent self-moderation

    IF v_target.user_id = v_actor THEN
        RAISE EXCEPTION
            'You cannot perform this action on yourself.';
    END IF;


    -- ======================================
    -- TRANSFER HOST
    -- ======================================

    IF p_action = 'transfer' THEN

        IF NOT EXISTS (

            SELECT 1
            FROM private.player_heartbeats

            WHERE member_id = v_target.id
            AND last_seen >=
                NOW() - INTERVAL '45 seconds'

        ) THEN

            RAISE EXCEPTION
                'Player is currently disconnected.';

        END IF;

        -- Assign new host

        UPDATE public.rooms
        SET
            host_id = v_target.user_id,
            membership_version = membership_version + 1
        WHERE id = p_room_id;

        -- Automatically ready new host

        UPDATE public.room_members
        SET is_ready = TRUE
        WHERE id = v_target.id;

        -- Previous host becomes regular player

        UPDATE public.room_members
        SET is_ready = FALSE
        WHERE room_id = p_room_id
        AND user_id = v_actor;

        RETURN;

    END IF;


    -- ======================================
    -- BAN PLAYER
    -- ======================================

    IF p_action = 'ban' THEN

        INSERT INTO private.room_bans (
            room_id,
            user_id,
            banned_by
        )
        VALUES (
            p_room_id,
            v_target.user_id,
            v_actor
        )
        ON CONFLICT (room_id, user_id)
        DO NOTHING;

    END IF;


    -- ======================================
    -- RECORD KICK OR BAN
    -- ======================================

    INSERT INTO private.room_removals (
        member_id,
        room_id,
        user_id,
        removal_type
    )
    VALUES (
        v_target.id,
        p_room_id,
        v_target.user_id,
        p_action
    );


    -- ======================================
    -- REMOVE PLAYER
    -- ======================================

    DELETE FROM public.room_members
    WHERE id = v_target.id;

    -- Notify remaining lobby members

    UPDATE public.rooms
    SET membership_version = membership_version + 1
    WHERE id = p_room_id;

END;
$$;


-- ==========================================
-- 5. CHECK WHY A PLAYER WAS REMOVED
-- ==========================================

CREATE OR REPLACE FUNCTION public.get_removal_reason(
    p_member_id UUID
)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT removal_type
    FROM private.room_removals

    WHERE member_id = p_member_id
    AND user_id = auth.uid();
$$;


-- ==========================================
-- 6. FUNCTION PERMISSIONS
-- ==========================================

REVOKE ALL ON FUNCTION
public.moderate_player(UUID, UUID, TEXT)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.get_removal_reason(UUID)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.moderate_player(UUID, UUID, TEXT)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.get_removal_reason(UUID)
TO authenticated;

COMMIT;
