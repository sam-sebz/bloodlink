SET search_path TO bloodlink;
-- Allocation search: only AVAILABLE units, read in expiry order per component (matches ORDER BY expires_at);
-- blood_group is INCLUDEd so compatibility filtering happens without visiting the table
CREATE INDEX IF NOT EXISTS idx_units_available ON blood_units(component, expires_at) INCLUDE (blood_group) WHERE status = 'AVAILABLE';
-- Donor's donation history (eligibility check)
CREATE INDEX IF NOT EXISTS idx_donations_donor ON donations(donor_id, donated_at DESC);
-- Donor search by group and city (outreach)
CREATE INDEX IF NOT EXISTS idx_donors_group_city ON donors(blood_group, city);
ANALYZE;
