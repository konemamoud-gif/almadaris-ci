-- schema45: بيانات عمل الموظف (للشهادة): المرحلة والفصول والأقسام والمواد
-- Données de service du personnel (attestation de travail)
alter table public.staff add column if not exists work_info jsonb;
