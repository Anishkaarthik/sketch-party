BEGIN;

-- ==========================================
-- 1. CHAT MESSAGES TABLE
-- ==========================================

CREATE TABLE public.chat_messages (

    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    room_id UUID NOT NULL
        REFERENCES public.rooms(id)
        ON DELETE CASCADE,

    sender_id UUID
        REFERENCES auth.users(id)
        ON DELETE SET NULL,

    username TEXT NOT NULL,

    message TEXT NOT NULL
        CHECK (
            char_length(trim(message))
            BETWEEN 1 AND 300
        ),

    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()

);

ALTER TABLE public.chat_messages
ENABLE ROW LEVEL SECURITY;


-- ==========================================
-- 2. TYPING STATUS TABLE
-- ==========================================

CREATE TABLE public.chat_typing (

    member_id UUID PRIMARY KEY
        REFERENCES public.room_members(id)
        ON DELETE CASCADE,

    room_id UUID NOT NULL
        REFERENCES public.rooms(id)
        ON DELETE CASCADE,

    user_id UUID NOT NULL
        REFERENCES auth.users(id)
        ON DELETE CASCADE,

    username TEXT NOT NULL,

    typing_until TIMESTAMPTZ NOT NULL DEFAULT NOW()

);

ALTER TABLE public.chat_typing
ENABLE ROW LEVEL SECURITY;


-- ==========================================
-- 3. DATABASE INDEXES
-- ==========================================

CREATE INDEX chat_messages_room_time_index
ON public.chat_messages(room_id, created_at DESC);

CREATE INDEX chat_messages_sender_index
ON public.chat_messages(
    room_id,
    sender_id,
    created_at DESC
);

CREATE INDEX chat_typing_room_index
ON public.chat_typing(room_id);


-- ==========================================
-- 4. TABLE PERMISSIONS
-- ==========================================

REVOKE ALL ON public.chat_messages
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON public.chat_typing
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON public.chat_messages
TO authenticated;

GRANT SELECT ON public.chat_typing
TO authenticated;


-- ==========================================
-- 5. MESSAGE READ POLICY
-- ==========================================

CREATE POLICY "Room members can read chat"
ON public.chat_messages
FOR SELECT
TO authenticated
USING (
    private.is_room_member(room_id)
);


-- ==========================================
-- 6. TYPING STATUS READ POLICY
-- ==========================================

CREATE POLICY "Room members can view typing"
ON public.chat_typing
FOR SELECT
TO authenticated
USING (
    private.is_room_member(room_id)
);


-- ==========================================
-- 7. SEND MESSAGE FUNCTION
-- ==========================================

CREATE OR REPLACE FUNCTION public.send_chat_message(
    p_room_id UUID,
    p_message TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_user_id UUID;
    v_member public.room_members%ROWTYPE;
    v_room public.rooms%ROWTYPE;
    v_message TEXT;
    v_message_id UUID;

BEGIN

    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    -- Validate room

    SELECT *
    INTO v_room
    FROM public.rooms
    WHERE id = p_room_id
    FOR SHARE;

    IF NOT FOUND OR v_room.status <> 'waiting' THEN
        RAISE EXCEPTION 'Lobby chat is unavailable.';
    END IF;

    -- Check chat settings

    IF NOT COALESCE(
        (v_room.settings ->> 'chat_enabled')::BOOLEAN,
        FALSE
    ) THEN

        RAISE EXCEPTION
            'Chat has been disabled by the host.';

    END IF;

    -- Verify membership and serialize sends

    SELECT *
    INTO v_member
    FROM public.room_members
    WHERE room_id = p_room_id
    AND user_id = v_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not a room member.';
    END IF;

    -- Validate message

    v_message := regexp_replace(
        p_message,
        '^[[:space:]]+|[[:space:]]+$',
        '',
        'g'
    );

    IF v_message IS NULL
       OR char_length(v_message) NOT BETWEEN 1 AND 300
    THEN

        RAISE EXCEPTION
            'Message must contain 1 to 300 characters.';

    END IF;

    -- Prevent message spam

    IF EXISTS (

        SELECT 1
        FROM public.chat_messages

        WHERE room_id = p_room_id
        AND sender_id = v_user_id

        AND created_at >
            clock_timestamp() - INTERVAL '1 second'

    ) THEN

        RAISE EXCEPTION
            'Please wait before sending another message.';

    END IF;

    -- Save message

    INSERT INTO public.chat_messages (
        room_id,
        sender_id,
        username,
        message,
        created_at
    )
    VALUES (
        p_room_id,
        v_user_id,
        v_member.username,
        v_message,
        clock_timestamp()
    )
    RETURNING id INTO v_message_id;

    -- Clear typing indicator

    UPDATE public.chat_typing
    SET typing_until = NOW()
    WHERE member_id = v_member.id;

    RETURN v_message_id;

END;
$$;


-- ==========================================
-- 8. UPDATE TYPING STATUS
-- ==========================================

CREATE OR REPLACE FUNCTION public.set_chat_typing(
    p_room_id UUID,
    p_typing BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_member public.room_members%ROWTYPE;

BEGIN

    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    IF NOT EXISTS (

        SELECT 1
        FROM public.rooms

        WHERE id = p_room_id
        AND status = 'waiting'

        AND COALESCE(
            (settings ->> 'chat_enabled')::BOOLEAN,
            FALSE
        )

    ) THEN

        RAISE EXCEPTION 'Chat unavailable.';

    END IF;

    SELECT *
    INTO v_member
    FROM public.room_members

    WHERE room_id = p_room_id
    AND user_id = auth.uid();

    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not a room member.';
    END IF;

    INSERT INTO public.chat_typing (
        member_id,
        room_id,
        user_id,
        username,
        typing_until
    )
    VALUES (
        v_member.id,
        p_room_id,
        auth.uid(),
        v_member.username,

        CASE
            WHEN p_typing THEN NOW() + INTERVAL '4 seconds'
            ELSE NOW()
        END
    )

    ON CONFLICT (member_id)

    DO UPDATE SET

        typing_until = EXCLUDED.typing_until

    WHERE NOT p_typing
    OR public.chat_typing.typing_until
        <= NOW() + INTERVAL '3 seconds';

END;
$$;


-- ==========================================
-- 9. HOST MESSAGE MODERATION
-- ==========================================

CREATE OR REPLACE FUNCTION public.delete_chat_message(
    p_room_id UUID,
    p_message_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_host_id UUID;

BEGIN

    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    SELECT host_id
    INTO v_host_id
    FROM public.rooms

    WHERE id = p_room_id
    AND status = 'waiting'
    FOR SHARE;

    IF NOT FOUND
       OR v_host_id IS DISTINCT FROM auth.uid()
    THEN

        RAISE EXCEPTION
            'Only the host can remove messages.';

    END IF;

    UPDATE public.chat_messages

    SET
        message = 'Message removed by host',
        is_deleted = TRUE

    WHERE id = p_message_id
    AND room_id = p_room_id
    AND is_deleted = FALSE;

    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Message unavailable or already removed.';

    END IF;

END;
$$;


-- ==========================================
-- 10. FUNCTION PERMISSIONS
-- ==========================================

REVOKE ALL ON FUNCTION
public.send_chat_message(UUID, TEXT)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.set_chat_typing(UUID, BOOLEAN)
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION
public.delete_chat_message(UUID, UUID)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.send_chat_message(UUID, TEXT)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.set_chat_typing(UUID, BOOLEAN)
TO authenticated;

GRANT EXECUTE ON FUNCTION
public.delete_chat_message(UUID, UUID)
TO authenticated;


-- ==========================================
-- 11. ENABLE REALTIME
-- ==========================================

DO $$
BEGIN

    IF NOT EXISTS (

        SELECT 1
        FROM pg_publication_tables

        WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'chat_messages'

    ) THEN

        ALTER PUBLICATION supabase_realtime
        ADD TABLE public.chat_messages;

    END IF;

    IF NOT EXISTS (

        SELECT 1
        FROM pg_publication_tables

        WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'chat_typing'

    ) THEN

        ALTER PUBLICATION supabase_realtime
        ADD TABLE public.chat_typing;

    END IF;

END;
$$;

COMMIT;
