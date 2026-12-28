BEGIN;

-- ==========================================
-- 1. ENABLE CRON
-- ==========================================


-- ==========================================
-- 2. TRACK EMPTY ROOMS
-- ==========================================

ALTER TABLE public.rooms
ADD COLUMN IF NOT EXISTS empty_since TIMESTAMPTZ;


-- ==========================================
-- 3. RESET EMPTY TIMER WHEN SOMEONE JOINS
-- ==========================================

CREATE OR REPLACE FUNCTION private.reset_empty_timer()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN

    UPDATE public.rooms
    SET empty_since = NULL
    WHERE id = NEW.room_id
    AND empty_since IS NOT NULL;

    RETURN NEW;

END;
$$;

REVOKE ALL ON FUNCTION private.reset_empty_timer()
FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS reset_room_empty_timer
ON public.room_members;

CREATE TRIGGER reset_room_empty_timer
AFTER INSERT ON public.room_members
FOR EACH ROW
EXECUTE FUNCTION private.reset_empty_timer();


-- ==========================================
-- 4. AUTOMATIC ROOM CLEANUP
-- ==========================================

CREATE OR REPLACE FUNCTION private.cleanup_rooms()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE

    v_room RECORD;
    v_new_host UUID;
    v_removed INTEGER;
    v_remaining INTEGER;
    v_last_activity TIMESTAMPTZ;

BEGIN

    -- Process only waiting rooms

    FOR v_room IN

        SELECT
            id,
            host_id,
            empty_since,
            created_at

        FROM public.rooms

        WHERE status = 'waiting'

        FOR UPDATE SKIP LOCKED

    LOOP

        -- Record most recent activity before deletion

        SELECT MAX(
            COALESCE(hb.last_seen, rm.joined_at)
        )
        INTO v_last_activity

        FROM public.room_members rm

        LEFT JOIN private.player_heartbeats hb
        ON hb.member_id = rm.id

        WHERE rm.room_id = v_room.id;


        -- Remove memberships older than 60 seconds
        -- without a recent heartbeat

        DELETE FROM public.room_members rm

        WHERE rm.room_id = v_room.id

        AND COALESCE(
            (
                SELECT hb.last_seen
                FROM private.player_heartbeats hb
                WHERE hb.member_id = rm.id
            ),
            rm.joined_at
        ) < NOW() - INTERVAL '60 seconds';


        GET DIAGNOSTICS v_removed = ROW_COUNT;


        -- Count remaining members

        SELECT COUNT(*)
        INTO v_remaining

        FROM public.room_members

        WHERE room_id = v_room.id;


        -- ==================================
        -- EMPTY ROOM HANDLING
        -- ==================================

        IF v_remaining = 0 THEN

            IF v_room.empty_since IS NULL THEN

                UPDATE public.rooms

                SET
                    host_id = NULL,

                    empty_since = COALESCE(
                        v_last_activity,
                        NOW()
                    ),

                    membership_version =
                        membership_version + 1

                WHERE id = v_room.id;

            END IF;


            -- Close after five minutes of inactivity

            IF COALESCE(
                v_room.empty_since,
                v_last_activity,
                NOW()
            ) <= NOW() - INTERVAL '5 minutes'
            THEN

                UPDATE public.rooms

                SET
                    status = 'closed',
                    host_id = NULL

                WHERE id = v_room.id;

            END IF;

            CONTINUE;

        END IF;


        -- ==================================
        -- AUTOMATIC HOST MIGRATION
        -- ==================================

        IF v_room.host_id IS NULL

        OR NOT EXISTS (

            SELECT 1

            FROM public.room_members

            WHERE room_id = v_room.id
            AND user_id = v_room.host_id

        ) THEN

            -- Find earliest recently active member

            SELECT rm.user_id
            INTO v_new_host

            FROM public.room_members rm

            JOIN private.player_heartbeats hb
            ON hb.member_id = rm.id

            WHERE rm.room_id = v_room.id

            AND hb.last_seen >=
                NOW() - INTERVAL '45 seconds'

            ORDER BY rm.joined_at ASC, rm.id ASC

            LIMIT 1;


            -- Transfer ownership

            UPDATE public.rooms

            SET host_id = v_new_host

            WHERE id = v_room.id
            AND host_id IS DISTINCT FROM v_new_host;


            -- Automatically ready the new host

            IF v_new_host IS NOT NULL THEN

                UPDATE public.room_members

                SET is_ready = TRUE

                WHERE room_id = v_room.id
                AND user_id = v_new_host;

            END IF;

        END IF;


        -- ==================================
        -- NOTIFY LOBBY OF MEMBERSHIP CHANGES
        -- ==================================

        IF v_removed > 0 THEN

            UPDATE public.rooms

            SET membership_version =
                membership_version + 1

            WHERE id = v_room.id;

        END IF;

    END LOOP;

END;
$$;


-- ==========================================
-- 5. RESTRICT FUNCTION ACCESS
-- ==========================================

REVOKE ALL ON FUNCTION private.cleanup_rooms()
FROM PUBLIC, anon, authenticated;


-- ==========================================
-- 6. SCHEDULE AUTOMATIC CLEANUP
-- ==========================================

SELECT cron.schedule(
    'sketch-party-room-cleanup',
    '15 seconds',
    'SELECT private.cleanup_rooms();'
);

COMMIT;
