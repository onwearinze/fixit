-- Recovered from the current production constraint definition.
ALTER TABLE private.email_delivery_log
  DROP CONSTRAINT IF EXISTS email_delivery_log_email_type_check;
ALTER TABLE private.email_delivery_log
  ADD CONSTRAINT email_delivery_log_email_type_check
  CHECK (
    email_type = ANY (ARRAY[
      'locality_verification_reminder'::text,
      'weekly_participation'::text,
      'inactivity_day_85'::text,
      'inactivity_day_87'::text,
      'inactivity_day_89'::text
    ])
    OR email_type LIKE 'fixit_service_announcement_%'
  );
