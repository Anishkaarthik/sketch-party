BEGIN;

-- ==========================================
-- 1. ROOM MANAGEMENT COLUMNS
-- ==========================================

ALTER TABLE public.rooms
ADD COLUMN IF NOT EXISTS membership_version
INTEGER NOT NULL DEFAULT 0;

-- Allow a room temporarily to have no host
-- when all remaining players are disconnected.

ALTER TABLE public.rooms
ALTER COLUMN host_id DROP NOT NULL;


-- ==========================================
-- 2. PRIVATE CONNECTION TRACKING
-- ==========================================

CREATE SCHEMA IF NOT EXISTS private;

CREATE TABLE IF NOT EXISTS private.player_heartbeats (

    member_id UUID PRIMARY KEY
        REFERENCES public.room_members(id)
        ON DELETE CASCADE,

    last_seen TIMESTAMPTZ NOT NULL DEFAULT NOW()

);

REVOKE ALL ON private.player_heartbeats
FROM PUBLIC, anon, authenticated;


-- ==========================================
-- 3. UPDATE PLAYER HEARTBEAT
-- ==========================================

CREATE OR REPLACE FUNCTION public.update_heartbeat(
    p_room_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_member_id UUID;
    v_host_id UUID;
    v_status TEXT;
BEGIN

    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    SELECT host_id, status
    INTO v_host_id, v_status
    FROM public.rooms
    WHERE id = p_room_id
    FOR UPDATE;

    IF NOT FOUND OR v_status = 'closed' THEN
        RAISE EXCEPTION 'Room unavailable.';
    END IF;

    SELECT id INTO v_member_id
    FROM public.room_members
    WHERE room_id = p_room_id
    AND user_id = v_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not a room member.';
    END IF;

    INSERT INTO private.player_heartbeats (
        member_id,
        last_seen
    )
    VALUES (
        v_member_id,
        NOW()
    )
    ON CONFLICT (member_id)
    DO UPDATE SET last_seen = NOW();

    -- Restore a host if the room has none

    IF v_host_id IS NULL AND v_status = 'waiting' THEN

        UPDATE public.rooms
        SET host_id = v_user_id
        WHERE id = p_room_id;

        UPDATE public.room_members
        SET is_ready = TRUE
        WHERE id = v_member_id;

    END IF;

END;
$$;


-- ==========================================
-- 4. LEAVE ROOM AND TRANSFER HOST
-- ==========================================

CREATE OR REPLACE FUNCTION public.leave_room(
    p_room_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_room public.rooms%ROWTYPE;
    v_new_host UUID;
    v_remaining_players INTEGER;
BEGIN

    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    -- Lock room during membership changes

    SELECT *
    INTO v_room
    FROM public.rooms
    WHERE id = p_room_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Room does not exist.';
    END IF;

    IF v_room.status <> 'waiting' THEN
        RAISE EXCEPTION
            'Leaving is only available in the waiting lobby.';
    END IF;

    -- Remove only the authenticated player

    DELETE FROM public.room_members
    WHERE room_id = p_room_id
    AND user_id = v_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'You are not a member of this room.';
    END IF;

    -- Count remaining members

    SELECT COUNT(*)
    INTO v_remaining_players
    FROM public.room_members
    WHERE room_id = p_room_id;

    -- Close room when everyone explicitly leaves

    IF v_remaining_players = 0 THEN

        UPDATE public.rooms
        SET
            status = 'closed',
            host_id = NULL,
            membership_version = membership_version + 1
        WHERE id = p_room_id;

        RETURN;

    END IF;

    -- Transfer host if departing player owns room

    IF v_room.host_id = v_user_id THEN

        SELECT rm.user_id
        INTO v_new_host
        FROM public.room_members rm
        JOIN private.player_heartbeats hb
            ON hb.member_id = rm.id
        WHERE rm.room_id = p_room_id
        AND hb.last_seen >= NOW() - INTERVAL '45 seconds'
        ORDER BY rm.joined_at ASC, rm.id ASC
        LIMIT 1;

        UPDATE public.rooms
        SET host_id = v_new_host
        WHERE id = p_room_id;

        -- Automatically ready the new host

        IF v_new_host IS NOT NULL THEN

            UPDATE public.room_members
            SET is_ready = TRUE
            WHERE room_id = p_room_id
            AND user_id = v_new_host;

        END IF;

    END IF;

    -- Notify remaining clients through room update

    UPDATE public.rooms
    SET membership_version = membership_version + 1
    WHERE id = p_room_id;

END;
$$;


-- ==========================================
-- 5. UPDATE READY STATUS POLICY
-- ==========================================

DROP POLICY IF EXISTS "Players update own readiness"
ON public.room_members;

CREATE POLICY "Players update own readiness"
ON public.room_members
FOR UPDATE
TO authenticated
USING (
    user_id = auth.uid()
    AND EXISTS (
        SELECT 1
        FROM public.rooms r
        WHERE r.id = room_members.room_id
        AND r.status = 'waiting'
        AND r.host_id IS DISTINCT FROM auth.uid()
    )
)
WITH CHECK (
    user_id = auth.uid()
);


-- ==========================================
-- 6. FUNCTION PERMISSIONS
-- ==========================================

REVOKE ALL ON FUNCTION
public.update_heartbeat(UUID)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.leave_room(UUID)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.update_heartbeat(UUID)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.leave_room(UUID)
TO authenticated;

COMMIT;
