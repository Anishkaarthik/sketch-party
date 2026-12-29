BEGIN;

-- ==========================================
-- 1. ADD ROOM CLOSURE TIMESTAMP
-- ==========================================

ALTER TABLE public.rooms
ADD COLUMN IF NOT EXISTS closed_at TIMESTAMPTZ;


-- ==========================================
-- 2. RECORD WHEN A ROOM CLOSES
-- ==========================================

CREATE OR REPLACE FUNCTION private.track_room_closure()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN

    IF NEW.status = 'closed' THEN

        IF TG_OP = 'INSERT' THEN

            NEW.closed_at := NOW();

        ELSIF OLD.status IS DISTINCT FROM 'closed' THEN

            NEW.closed_at := NOW();

        ELSE

            NEW.closed_at := COALESCE(
                OLD.closed_at,
                NOW()
            );

        END IF;

    ELSE

        NEW.closed_at := NULL;

    END IF;

    RETURN NEW;

END;
$$;

REVOKE ALL ON FUNCTION
private.track_room_closure()
FROM PUBLIC, anon, authenticated;


-- ==========================================
-- 3. AUTOMATIC CLOSURE TRIGGER
-- ==========================================

DROP TRIGGER IF EXISTS track_room_closure_trigger
ON public.rooms;

CREATE TRIGGER track_room_closure_trigger

BEFORE INSERT OR UPDATE OF status

ON public.rooms

FOR EACH ROW

EXECUTE FUNCTION private.track_room_closure();


-- ==========================================
-- 4. HANDLE PREVIOUSLY CLOSED ROOMS
-- ==========================================

UPDATE public.rooms

SET closed_at = NOW()

WHERE status = 'closed'
AND closed_at IS NULL;


-- ==========================================
-- 5. IMPROVE CLEANUP QUERY PERFORMANCE
-- ==========================================

CREATE INDEX IF NOT EXISTS rooms_closed_at_index

ON public.rooms(closed_at)

WHERE status = 'closed';


-- ==========================================
-- 6. DELETE EXPIRED CLOSED ROOMS
-- ==========================================

CREATE OR REPLACE FUNCTION private.purge_closed_rooms()

RETURNS INTEGER

LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''

AS $$
DECLARE

    v_room_id UUID;

    v_deleted_count INTEGER := 0;

BEGIN

    -- Find closed rooms older than 24 hours

    FOR v_room_id IN

        SELECT r.id

        FROM public.rooms r

        WHERE r.status = 'closed'

        AND r.closed_at IS NOT NULL

        AND r.closed_at <= NOW() - INTERVAL '24 hours'

        AND NOT EXISTS (

            SELECT 1
            FROM public.game_sessions gs
            WHERE gs.room_id = r.id

        )

        AND NOT EXISTS (

            SELECT 1
            FROM public.room_members rm
            WHERE rm.room_id = r.id

        )

        ORDER BY r.closed_at

        LIMIT 500

        FOR UPDATE OF r SKIP LOCKED

    LOOP

        -- Recheck eligibility before deletion

        DELETE FROM public.rooms r

        WHERE r.id = v_room_id

        AND r.status = 'closed'

        AND r.closed_at <= NOW() - INTERVAL '24 hours'

        AND NOT EXISTS (

            SELECT 1
            FROM public.game_sessions gs
            WHERE gs.room_id = r.id

        )

        AND NOT EXISTS (

            SELECT 1
            FROM public.room_members rm
            WHERE rm.room_id = r.id

        );

        IF FOUND THEN

            v_deleted_count := v_deleted_count + 1;

        END IF;

    END LOOP;

    RETURN v_deleted_count;

END;
$$;


-- ==========================================
-- 7. RESTRICT CLEANUP FUNCTION ACCESS
-- ==========================================

REVOKE ALL ON FUNCTION

private.purge_closed_rooms()

FROM PUBLIC, anon, authenticated;


-- ==========================================
-- 8. SCHEDULE HOURLY CLEANUP
-- ==========================================

SELECT cron.schedule(

    'sketch-party-room-purge',

    '0 * * * *',

    'SELECT private.purge_closed_rooms();'

);

COMMIT;
