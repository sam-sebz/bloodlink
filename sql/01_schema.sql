-- BloodLink: blood bank inventory, donor eligibility and hospital request matching (PostgreSQL 16)
DROP SCHEMA IF EXISTS bloodlink CASCADE;
CREATE SCHEMA bloodlink;
SET search_path TO bloodlink;

CREATE TABLE blood_groups (
    code        VARCHAR(3) PRIMARY KEY CHECK (code IN ('O-','O+','A-','A+','B-','B+','AB-','AB+'))
);

-- Red-cell compatibility: which donor group can be given to which recipient group
CREATE TABLE compatibility (
    donor_group      VARCHAR(3) REFERENCES blood_groups(code),
    recipient_group  VARCHAR(3) REFERENCES blood_groups(code),
    PRIMARY KEY (donor_group, recipient_group)
);

CREATE TABLE components (
    code            VARCHAR(10) PRIMARY KEY CHECK (code IN ('RBC','PLATELETS','PLASMA')),
    shelf_life      INTERVAL NOT NULL CHECK (shelf_life > INTERVAL '0')
);

CREATE TABLE blood_banks (
    bank_id     SERIAL PRIMARY KEY,
    name        VARCHAR(120) NOT NULL UNIQUE,
    city        VARCHAR(60)  NOT NULL
);

CREATE TABLE hospitals (
    hospital_id SERIAL PRIMARY KEY,
    name        VARCHAR(120) NOT NULL UNIQUE,
    city        VARCHAR(60)  NOT NULL
);

CREATE TABLE donors (
    donor_id     SERIAL PRIMARY KEY,
    full_name    VARCHAR(120) NOT NULL,
    phone        CHAR(10) NOT NULL UNIQUE CHECK (phone ~ '^[6-9][0-9]{9}$'),
    blood_group  VARCHAR(3) NOT NULL REFERENCES blood_groups(code),
    date_of_birth DATE NOT NULL,
    weight_kg    NUMERIC(5,1) NOT NULL CHECK (weight_kg BETWEEN 20 AND 250),
    city         VARCHAR(60) NOT NULL
);

CREATE TABLE donations (
    donation_id  BIGSERIAL PRIMARY KEY,
    donor_id     INT NOT NULL REFERENCES donors(donor_id),
    bank_id      INT NOT NULL REFERENCES blood_banks(bank_id),
    donated_at   TIMESTAMPTZ NOT NULL,
    hb_g_dl      NUMERIC(4,1) NOT NULL CHECK (hb_g_dl BETWEEN 5 AND 25)
);

CREATE TABLE blood_units (
    unit_id      BIGSERIAL PRIMARY KEY,
    donation_id  BIGINT NOT NULL REFERENCES donations(donation_id),
    bank_id      INT NOT NULL REFERENCES blood_banks(bank_id),
    blood_group  VARCHAR(3) NOT NULL REFERENCES blood_groups(code),
    component    VARCHAR(10) NOT NULL REFERENCES components(code),
    collected_at TIMESTAMPTZ NOT NULL,
    expires_at   TIMESTAMPTZ NOT NULL,
    status       VARCHAR(10) NOT NULL DEFAULT 'AVAILABLE'
                 CHECK (status IN ('AVAILABLE','RESERVED','ISSUED','EXPIRED')),
    CONSTRAINT expiry_after_collection CHECK (expires_at > collected_at),
    CONSTRAINT one_component_per_donation UNIQUE (donation_id, component)
);

CREATE TABLE blood_requests (
    request_id    BIGSERIAL PRIMARY KEY,
    hospital_id   INT NOT NULL REFERENCES hospitals(hospital_id),
    blood_group   VARCHAR(3) NOT NULL REFERENCES blood_groups(code),
    component     VARCHAR(10) NOT NULL REFERENCES components(code),
    units_needed  INT NOT NULL CHECK (units_needed BETWEEN 1 AND 20),
    urgency       VARCHAR(10) NOT NULL CHECK (urgency IN ('EMERGENCY','URGENT','ROUTINE')),
    status        VARCHAR(10) NOT NULL DEFAULT 'PENDING'
                  CHECK (status IN ('PENDING','PARTIAL','FULFILLED','CANCELLED')),
    requested_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- A unit can be allocated to at most one request (UNIQUE on unit_id)
CREATE TABLE allocations (
    allocation_id BIGSERIAL PRIMARY KEY,
    request_id    BIGINT NOT NULL REFERENCES blood_requests(request_id),
    unit_id       BIGINT NOT NULL UNIQUE REFERENCES blood_units(unit_id),
    allocated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Batch job log (for the nightly expiry job)
CREATE TABLE job_runs (
    run_id        BIGSERIAL PRIMARY KEY,
    job_name      VARCHAR(60) NOT NULL,
    started_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    finished_at   TIMESTAMPTZ,
    rows_affected INT,
    status        VARCHAR(10) NOT NULL DEFAULT 'RUNNING' CHECK (status IN ('RUNNING','SUCCESS','FAILED'))
);
