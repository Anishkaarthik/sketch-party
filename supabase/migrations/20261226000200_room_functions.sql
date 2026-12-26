BEGIN;

-- ==========================================
-- FUNCTION 1: GENERATE ROOM CODE
-- ==========================================

CREATE OR REPLACE FUNCTION public.generate_room_code()
RETURNS TEXT
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    characters TEXT :=
        'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

    generated_code TEXT := '';
    i INTEGER;
BEGIN

    FOR i IN 1..6 LOOP

        generated_code := generated_code ||
            substr(
                characters,
                floor(random() * length(characters))::int + 1,
                1
            );

    END LOOP;

    RETURN generated_code;

END;
$$;


-- ==========================================
-- FUNCTION 2: CREATE ROOM
-- ==========================================

CREATE OR REPLACE FUNCTION public.create_room(
    p_username TEXT,
    p_max_players INTEGER DEFAULT 12
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    current_user_id UUID;
    new_room_id UUID;
    new_room_code TEXT;
    attempt INTEGER;
BEGIN

    -- Get authenticated player
    current_user_id := auth.uid();

    IF current_user_id IS NULL THEN
        RAISE EXCEPTION 'You must be logged in.';
    END IF;

    -- Validate username
    IF p_username IS NULL
       OR char_length(trim(p_username)) NOT BETWEEN 1 AND 24
    THEN
        RAISE EXCEPTION 'Invalid player name.';
    END IF;

    -- Validate room capacity
    IF p_max_players IS NULL
       OR p_max_players NOT BETWEEN 4 AND 12
    THEN
        RAISE EXCEPTION
            'Maximum players must be between 4 and 12.';
    END IF;

    -- Generate code and create room
    FOR attempt IN 1..10 LOOP

        new_room_code := public.generate_room_code();

        INSERT INTO public.rooms (
            room_code,
            host_id,
            max_players,
            status
        )
        VALUES (
            new_room_code,
            current_user_id,
            p_max_players,
            'waiting'
        )
        ON CONFLICT (room_code) DO NOTHING
        RETURNING id INTO new_room_id;

        EXIT WHEN new_room_id IS NOT NULL;

    END LOOP;

    IF new_room_id IS NULL THEN
        RAISE EXCEPTION
            'Unable to generate a room code. Try again.';
    END IF;

    -- Add host to room members
    INSERT INTO public.room_members (
        room_id,
        user_id,
        username,
        is_ready
    )
    VALUES (
        new_room_id,
        current_user_id,
        trim(p_username),
        TRUE
    );

    RETURN new_room_code;

END;
$$;


-- ==========================================
-- FUNCTION 3: JOIN ROOM
-- ==========================================

CREATE OR REPLACE FUNCTION public.join_room(
    p_room_code TEXT,
    p_username TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    current_user_id UUID;
    selected_room public.rooms%ROWTYPE;
    player_count INTEGER;
BEGIN

    current_user_id := auth.uid();

    -- Check authentication
    IF current_user_id IS NULL THEN
        RAISE EXCEPTION 'You must be logged in.';
    END IF;

    -- Validate username
    IF p_username IS NULL
       OR char_length(trim(p_username)) NOT BETWEEN 1 AND 24
    THEN
        RAISE EXCEPTION 'Invalid player name.';
    END IF;

    -- Find and lock the room
    SELECT *
    INTO selected_room
    FROM public.rooms
    WHERE room_code = upper(trim(p_room_code))
    FOR UPDATE;

    -- Check whether room exists
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Room does not exist.';
    END IF;

    IF selected_room.status = 'closed' THEN
        RAISE EXCEPTION 'This room is closed.';
    END IF;

    -- Allow existing members to reconnect
    IF EXISTS (
        SELECT 1
        FROM public.room_members
        WHERE room_id = selected_room.id
        AND user_id = current_user_id
    ) THEN

        RETURN selected_room.room_code;

    END IF;

    -- Prevent new players joining active games
    IF selected_room.status <> 'waiting' THEN
        RAISE EXCEPTION
            'This room is not accepting new players.';
    END IF;

    -- Count current players
    SELECT COUNT(*)
    INTO player_count
    FROM public.room_members
    WHERE room_id = selected_room.id;

    -- Check room capacity
    IF player_count >= selected_room.max_players THEN
        RAISE EXCEPTION 'Room is full.';
    END IF;

    -- Prevent duplicate nicknames
    IF EXISTS (
        SELECT 1
        FROM public.room_members
        WHERE room_id = selected_room.id
        AND lower(trim(username)) = lower(trim(p_username))
    ) THEN

        RAISE EXCEPTION
            'This nickname is already taken in this room.';

    END IF;

    -- Add new player
    INSERT INTO public.room_members (
        room_id,
        user_id,
        username,
        is_ready
    )
    VALUES (
        selected_room.id,
        current_user_id,
        trim(p_username),
        FALSE
    );

    RETURN selected_room.room_code;

END;
$$;


-- ==========================================
-- FUNCTION PERMISSIONS
-- ==========================================

REVOKE ALL ON FUNCTION
public.generate_room_code()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.create_room(TEXT, INTEGER)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.join_room(TEXT, TEXT)
FROM PUBLIC, anon, authenticated;


-- Allow signed-in players to create rooms

GRANT EXECUTE ON FUNCTION
public.create_room(TEXT, INTEGER)
TO authenticated;


-- Allow signed-in players to join rooms

GRANT EXECUTE ON FUNCTION
public.join_room(TEXT, TEXT)
TO authenticated;

COMMIT;
