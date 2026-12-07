--
-- Schema only (P251, 8 December 2026). The data of this dump was removed: it held people's
-- phone numbers, e-mail addresses and password hashes, which do not belong in Git.
-- Its tables, columns, types and constraints are unchanged, so the code's notes that read
-- "the live schema (backup.sql)" still hold. Earlier commits still have the data: rewrite
-- the history (git filter-repo) or treat it as exposed.
--
--
-- PostgreSQL database dump
--

\restrict 41jcNQgcMZ570icxzyTah7HAghDGMzTAPczlduOECKWsGPCoHQUdWdzufInUvY5

-- Dumped from database version 16.11 (Ubuntu 16.11-0ubuntu0.24.04.1)
-- Dumped by pg_dump version 16.11 (Ubuntu 16.11-0ubuntu0.24.04.1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: account_type; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.account_type AS ENUM (
    'asset',
    'liability',
    'equity',
    'revenue',
    'expense'
);


ALTER TYPE public.account_type OWNER TO postgres;

--
-- Name: fraud_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.fraud_status AS ENUM (
    'unchecked',
    'passed',
    'failed',
    'manual_review'
);


ALTER TYPE public.fraud_status OWNER TO postgres;

--
-- Name: kyc_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.kyc_status AS ENUM (
    'pending',
    'approved',
    'rejected',
    'expired'
);


ALTER TYPE public.kyc_status OWNER TO postgres;

--
-- Name: ledger_type; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.ledger_type AS ENUM (
    'customer',
    'escrow',
    'treasury',
    'fee',
    'settlement'
);


ALTER TYPE public.ledger_type OWNER TO postgres;

--
-- Name: swap_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.swap_status AS ENUM (
    'pending',
    'processing',
    'completed',
    'failed',
    'cancelled'
);


ALTER TYPE public.swap_status OWNER TO postgres;

--
-- Name: enforce_balanced_journal(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.enforce_balanced_journal() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    total NUMERIC(20,4);
BEGIN
    -- Calculate the net balance of the entire journal
    -- If a row has both Debit and Credit, they cancel each other out
    SELECT SUM(
        (CASE WHEN debit_account IS NOT NULL THEN amount ELSE 0 END) - 
        (CASE WHEN credit_account IS NOT NULL THEN amount ELSE 0 END)
    )
    INTO total
    FROM swap_ledger
    WHERE journal_id = NEW.journal_id;

    -- Allowing a tiny margin for floating point errors, or strict 0
    IF total <> 0 THEN
        RAISE EXCEPTION 'Journal % is not balanced. Current net: %', NEW.journal_id, total;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.enforce_balanced_journal() OWNER TO postgres;

--
-- Name: load_participants_from_json(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.load_participants_from_json(json_file_path text) RETURNS text
    LANGUAGE plpgsql
    AS $$
DECLARE
    json_content TEXT;
    json_data JSONB;
    participant_key TEXT;
    participant_data JSONB;
    inserted_count INT := 0;
BEGIN
    -- Read the JSON file
    BEGIN
        json_content := pg_read_file(json_file_path, 0, 1000000);
    EXCEPTION WHEN OTHERS THEN
        RETURN 'Error reading file: ' || SQLERRM;
    END;
    
    -- Parse JSON
    BEGIN
        json_data := json_content::JSONB;
    EXCEPTION WHEN OTHERS THEN
        RETURN 'Error parsing JSON: ' || SQLERRM;
    END;
    
    -- Check if it has the expected structure
    IF json_data ? 'participants' THEN
        -- Loop through each participant
        FOR participant_key, participant_data IN SELECT * FROM jsonb_each(json_data->'participants')
        LOOP
            INSERT INTO participants (
                name,
                type,
                category,
                provider_code,
                auth_type,
                base_url,
                system_user_id,
                legal_entity_identifier,
                license_number,
                settlement_account,
                settlement_type,
                status,
                capabilities,
                resource_endpoints,
                phone_format,
                security_config,
                message_profile,
                routing_info
            ) VALUES (
                participant_key,
                participant_data->>'type',
                participant_data->>'category',
                participant_data->>'provider_code',
                participant_data->>'auth_type',
                participant_data->>'base_url',
                (participant_data->'identity'->>'system_user_id')::BIGINT,
                participant_data->'identity'->>'legal_entity_identifier',
                participant_data->'identity'->>'license_number',
                participant_data->'routing'->>'settlement_account',
                participant_data->'routing'->>'settlement_type',
                COALESCE(participant_data->>'status', 'ACTIVE'),
                participant_data->'capabilities',
                participant_data->'resource_endpoints',
                participant_data->'phone_format',
                participant_data->'security',
                participant_data->'message_profile',
                participant_data->'routing'
            )
            ON CONFLICT (name) DO UPDATE SET
                type = EXCLUDED.type,
                category = EXCLUDED.category,
                provider_code = EXCLUDED.provider_code,
                auth_type = EXCLUDED.auth_type,
                base_url = EXCLUDED.base_url,
                system_user_id = EXCLUDED.system_user_id,
                legal_entity_identifier = EXCLUDED.legal_entity_identifier,
                license_number = EXCLUDED.license_number,
                settlement_account = EXCLUDED.settlement_account,
                settlement_type = EXCLUDED.settlement_type,
                status = EXCLUDED.status,
                capabilities = EXCLUDED.capabilities,
                resource_endpoints = EXCLUDED.resource_endpoints,
                phone_format = EXCLUDED.phone_format,
                security_config = EXCLUDED.security_config,
                message_profile = EXCLUDED.message_profile,
                routing_info = EXCLUDED.routing_info,
                updated_at = CURRENT_TIMESTAMP;
                
            inserted_count := inserted_count + 1;
        END LOOP;
        
        RETURN format('Loaded %s participants successfully.', inserted_count);
    ELSE
        RETURN 'Invalid JSON format: missing "participants" key';
    END IF;
END;
$$;


ALTER FUNCTION public.load_participants_from_json(json_file_path text) OWNER TO postgres;

--
-- Name: prevent_hard_delete(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.prevent_hard_delete() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  RAISE EXCEPTION 'Hard deletes are forbidden on financial records per BoB/ECB standards';
END;
$$;


ALTER FUNCTION public.prevent_hard_delete() OWNER TO postgres;

--
-- Name: update_updated_at_column(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.update_updated_at_column() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.update_updated_at_column() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: account_freezes; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.account_freezes (
    freeze_id integer NOT NULL,
    account_id integer NOT NULL,
    reason text,
    frozen_by integer,
    start_time timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    end_time timestamp without time zone
);


ALTER TABLE public.account_freezes OWNER TO postgres;

--
-- Name: account_freezes_freeze_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.account_freezes_freeze_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.account_freezes_freeze_id_seq OWNER TO postgres;

--
-- Name: account_freezes_freeze_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.account_freezes_freeze_id_seq OWNED BY public.account_freezes.freeze_id;


--
-- Name: accounting_closures; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.accounting_closures (
    closure_date date NOT NULL,
    closed_by integer,
    closed_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    closure_type character varying(20),
    remarks text,
    CONSTRAINT accounting_closures_closure_type_check CHECK (((closure_type)::text = ANY ((ARRAY['EOD'::character varying, 'EOM'::character varying, 'EOY'::character varying])::text[])))
);


ALTER TABLE public.accounting_closures OWNER TO postgres;

--
-- Name: accounts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.accounts (
    account_id integer NOT NULL,
    user_id integer NOT NULL,
    account_number character varying(255),
    account_type character varying(50) DEFAULT 'checking'::character varying,
    balance numeric(20,4) DEFAULT 0.00,
    currency character varying(10) DEFAULT 'USD'::character varying,
    status character varying(50) DEFAULT 'active'::character varying,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.accounts OWNER TO postgres;

--
-- Name: accounts_account_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.accounts_account_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.accounts_account_id_seq OWNER TO postgres;

--
-- Name: accounts_account_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.accounts_account_id_seq OWNED BY public.accounts.account_id;


--
-- Name: api_keys; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.api_keys (
    id bigint NOT NULL,
    client_name character varying(100) NOT NULL,
    api_key character varying(255) NOT NULL,
    active boolean DEFAULT true,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    status character varying(50) DEFAULT 'ACTIVE'::character varying
);


ALTER TABLE public.api_keys OWNER TO postgres;

--
-- Name: api_keys_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.api_keys_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.api_keys_id_seq OWNER TO postgres;

--
-- Name: api_keys_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.api_keys_id_seq OWNED BY public.api_keys.id;


--
-- Name: api_message_logs; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.api_message_logs (
    log_id bigint NOT NULL,
    message_id character varying(100) NOT NULL,
    message_type character varying(50) NOT NULL,
    direction character varying(10) NOT NULL,
    participant_id bigint,
    participant_name character varying(100),
    endpoint character varying(255),
    request_payload jsonb,
    response_payload jsonb,
    http_status_code integer,
    curl_error text,
    success boolean DEFAULT false,
    duration_ms integer,
    retry_count integer DEFAULT 0,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    processed_at timestamp with time zone
);


ALTER TABLE public.api_message_logs OWNER TO postgres;

--
-- Name: api_message_logs_log_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.api_message_logs_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.api_message_logs_log_id_seq OWNER TO postgres;

--
-- Name: api_message_logs_log_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.api_message_logs_log_id_seq OWNED BY public.api_message_logs.log_id;


--
-- Name: atm_dispenses; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.atm_dispenses (
    id integer NOT NULL,
    atm_id character varying(50) NOT NULL,
    trace_number character varying(255) NOT NULL,
    amount numeric(20,4) NOT NULL,
    currency character varying(10) DEFAULT 'BWP'::character varying,
    status character varying(50) DEFAULT 'DISPENSED'::character varying,
    created_at timestamp without time zone DEFAULT now()
);


ALTER TABLE public.atm_dispenses OWNER TO postgres;

--
-- Name: atm_dispenses_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.atm_dispenses_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.atm_dispenses_id_seq OWNER TO postgres;

--
-- Name: atm_dispenses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.atm_dispenses_id_seq OWNED BY public.atm_dispenses.id;


--
-- Name: atm_requests; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.atm_requests (
    atm_request_id integer NOT NULL,
    atm_id character varying(50) NOT NULL,
    trace_number character varying(255) NOT NULL,
    request_time timestamp without time zone DEFAULT now(),
    status character varying(50) DEFAULT 'PENDING'::character varying,
    response jsonb,
    swap_number character varying(255),
    swap_pin character varying(20),
    user_phone character varying(20)
);


ALTER TABLE public.atm_requests OWNER TO postgres;

--
-- Name: atm_requests_atm_request_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.atm_requests_atm_request_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.atm_requests_atm_request_id_seq OWNER TO postgres;

--
-- Name: atm_requests_atm_request_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.atm_requests_atm_request_id_seq OWNED BY public.atm_requests.atm_request_id;


--
-- Name: atm_terminals; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.atm_terminals (
    atm_id character varying(50) NOT NULL,
    location text,
    status character varying(20) DEFAULT 'ACTIVE'::character varying,
    total_cash numeric(20,4) DEFAULT 0,
    reserved_cash numeric(20,4) DEFAULT 0,
    last_sync timestamp without time zone
);


ALTER TABLE public.atm_terminals OWNER TO postgres;

--
-- Name: audit_logs; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.audit_logs (
    id integer NOT NULL,
    entity character varying(255) NOT NULL,
    entity_id integer NOT NULL,
    action character varying(255) NOT NULL,
    category character varying(50) DEFAULT 'system'::character varying,
    severity character varying(50) DEFAULT 'info'::character varying,
    old_value text,
    new_value text,
    performed_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    performed_by integer NOT NULL,
    ip_address character varying(50),
    user_agent text,
    geo_location character varying(255)
);


ALTER TABLE public.audit_logs OWNER TO postgres;

--
-- Name: audit_logs_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.audit_logs_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.audit_logs_id_seq OWNER TO postgres;

--
-- Name: audit_logs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.audit_logs_id_seq OWNED BY public.audit_logs.id;


--
-- Name: cashouts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.cashouts (
    cashout_id integer NOT NULL,
    trace_number character varying(255) NOT NULL,
    cashout_reference character varying(255) NOT NULL,
    destination_bank_id integer NOT NULL,
    atm_id character varying(50),
    user_id integer NOT NULL,
    amount numeric(20,4) NOT NULL,
    currency character(3) DEFAULT 'BWP'::bpchar,
    status character varying(50) DEFAULT 'READY'::character varying,
    created_at timestamp without time zone DEFAULT now(),
    dispensed_at timestamp without time zone,
    swap_number character varying(255),
    swap_pin character varying(20),
    user_phone character varying(20),
    agent_id integer,
    source_bank_id integer
);


ALTER TABLE public.cashouts OWNER TO postgres;

--
-- Name: cashouts_cashout_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.cashouts_cashout_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.cashouts_cashout_id_seq OWNER TO postgres;

--
-- Name: cashouts_cashout_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.cashouts_cashout_id_seq OWNED BY public.cashouts.cashout_id;


--
-- Name: central_bank_link; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.central_bank_link (
    id integer NOT NULL,
    bank_id integer NOT NULL,
    link_status character varying(50) DEFAULT 'connected'::character varying,
    last_sync timestamp without time zone
);


ALTER TABLE public.central_bank_link OWNER TO postgres;

--
-- Name: central_bank_link_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.central_bank_link_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.central_bank_link_id_seq OWNER TO postgres;

--
-- Name: central_bank_link_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.central_bank_link_id_seq OWNED BY public.central_bank_link.id;


--
-- Name: chart_of_accounts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.chart_of_accounts (
    coa_code character varying(20) NOT NULL,
    coa_name character varying(255) NOT NULL,
    coa_type character varying(20),
    parent_coa_code character varying(20),
    is_customer_account boolean DEFAULT false,
    is_trust_account boolean DEFAULT false,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chart_of_accounts_coa_type_check CHECK (((coa_type)::text = ANY ((ARRAY['asset'::character varying, 'liability'::character varying, 'equity'::character varying, 'income'::character varying, 'expense'::character varying])::text[])))
);


ALTER TABLE public.chart_of_accounts OWNER TO postgres;

--
-- Name: data_retention_policies; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.data_retention_policies (
    entity_name character varying(100) NOT NULL,
    retention_years integer NOT NULL,
    legal_basis text,
    last_reviewed date
);


ALTER TABLE public.data_retention_policies OWNER TO postgres;

--
-- Name: disaster_recovery_tests; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.disaster_recovery_tests (
    test_id bigint NOT NULL,
    test_date date NOT NULL,
    test_type character varying(50),
    systems_tested text[],
    result character varying(20),
    issues_found text,
    resolved boolean DEFAULT false,
    signed_off_by integer,
    CONSTRAINT disaster_recovery_tests_result_check CHECK (((result)::text = ANY ((ARRAY['pass'::character varying, 'fail'::character varying, 'partial'::character varying])::text[])))
);


ALTER TABLE public.disaster_recovery_tests OWNER TO postgres;

--
-- Name: disaster_recovery_tests_test_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.disaster_recovery_tests_test_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.disaster_recovery_tests_test_id_seq OWNER TO postgres;

--
-- Name: disaster_recovery_tests_test_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.disaster_recovery_tests_test_id_seq OWNED BY public.disaster_recovery_tests.test_id;


--
-- Name: external_banks; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.external_banks (
    id integer NOT NULL,
    user_id integer NOT NULL,
    bank_name character varying(255) NOT NULL,
    account_number character varying(255) NOT NULL
);


ALTER TABLE public.external_banks OWNER TO postgres;

--
-- Name: external_banks_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.external_banks_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.external_banks_id_seq OWNER TO postgres;

--
-- Name: external_banks_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.external_banks_id_seq OWNED BY public.external_banks.id;


--
-- Name: hold_transactions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.hold_transactions (
    hold_id bigint NOT NULL,
    hold_reference character varying(100) NOT NULL,
    swap_reference character varying(100) NOT NULL,
    participant_id bigint,
    participant_name character varying(100),
    asset_type character varying(50) NOT NULL,
    amount numeric(20,8) NOT NULL,
    currency character(3) DEFAULT 'BWP'::bpchar,
    status character varying(20) DEFAULT 'ACTIVE'::character varying,
    hold_expiry timestamp with time zone,
    source_details jsonb,
    destination_institution character varying(100),
    destination_participant_id bigint,
    metadata jsonb,
    placed_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    released_at timestamp with time zone,
    debited_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.hold_transactions OWNER TO postgres;

--
-- Name: hold_transactions_hold_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.hold_transactions_hold_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.hold_transactions_hold_id_seq OWNER TO postgres;

--
-- Name: hold_transactions_hold_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.hold_transactions_hold_id_seq OWNED BY public.hold_transactions.hold_id;


--
-- Name: idempotency_keys; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.idempotency_keys (
    key_value character varying(255) NOT NULL,
    response jsonb,
    created_at timestamp without time zone DEFAULT now()
);


ALTER TABLE public.idempotency_keys OWNER TO postgres;

--
-- Name: incoming_pre_advice; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.incoming_pre_advice (
    id integer NOT NULL,
    trace_number character varying(255) NOT NULL,
    issuer_bank_id integer NOT NULL,
    destination_bank_id integer NOT NULL,
    user_id integer NOT NULL,
    amount numeric(20,4) NOT NULL,
    currency character(3) DEFAULT 'BWP'::bpchar,
    status character varying(50) DEFAULT 'AUTHORIZED'::character varying,
    cashout_reference character varying(255),
    created_at timestamp without time zone DEFAULT now(),
    completed_at timestamp without time zone,
    notified_to_vouchmorph boolean DEFAULT false,
    cashout_created_at timestamp without time zone
);


ALTER TABLE public.incoming_pre_advice OWNER TO postgres;

--
-- Name: incoming_pre_advice_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.incoming_pre_advice_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.incoming_pre_advice_id_seq OWNER TO postgres;

--
-- Name: incoming_pre_advice_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.incoming_pre_advice_id_seq OWNED BY public.incoming_pre_advice.id;


--
-- Name: instant_money_transactions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.instant_money_transactions (
    transaction_id integer NOT NULL,
    wallet_id integer NOT NULL,
    type character varying(50) NOT NULL,
    amount numeric(15,2) NOT NULL,
    reference character varying(255),
    related_account_id integer,
    status character varying(50) DEFAULT 'completed'::character varying,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.instant_money_transactions OWNER TO postgres;

--
-- Name: instant_money_transactions_transaction_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.instant_money_transactions_transaction_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.instant_money_transactions_transaction_id_seq OWNER TO postgres;

--
-- Name: instant_money_transactions_transaction_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.instant_money_transactions_transaction_id_seq OWNED BY public.instant_money_transactions.transaction_id;


--
-- Name: instant_money_transfers; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.instant_money_transfers (
    transfer_id integer NOT NULL,
    from_wallet_id integer NOT NULL,
    to_wallet_id integer NOT NULL,
    amount numeric(15,2) NOT NULL,
    reference character varying(255),
    status character varying(50) DEFAULT 'completed'::character varying,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.instant_money_transfers OWNER TO postgres;

--
-- Name: instant_money_transfers_transfer_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.instant_money_transfers_transfer_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.instant_money_transfers_transfer_id_seq OWNER TO postgres;

--
-- Name: instant_money_transfers_transfer_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.instant_money_transfers_transfer_id_seq OWNED BY public.instant_money_transfers.transfer_id;


--
-- Name: instant_money_vouchers; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.instant_money_vouchers (
    voucher_id integer NOT NULL,
    amount numeric(15,2) NOT NULL,
    currency character(3) DEFAULT 'BWP'::bpchar,
    created_by integer NOT NULL,
    recipient_phone character varying(255),
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    voucher_number character varying(255),
    voucher_pin character varying(255),
    redeemed_by integer,
    voucher_created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    voucher_expires_at timestamp without time zone,
    sat_purchased boolean DEFAULT false,
    sat_fee_paid_by character varying(50) DEFAULT 'sender'::character varying,
    sat_expires_at timestamp without time zone,
    redeemed_at timestamp without time zone,
    swap_made_at timestamp without time zone,
    holding_account character varying(64) DEFAULT 'VOUCHER-SUSPENSE'::character varying,
    status character varying(20) DEFAULT 'hold'::character varying NOT NULL,
    origin character varying(50) DEFAULT 'zurubank'::character varying NOT NULL,
    external_reference character varying(255),
    source_institution character varying(100),
    source_hold_reference character varying(255),
    CONSTRAINT instant_money_vouchers_origin_check CHECK (((origin)::text = ANY ((ARRAY['zurubank'::character varying, 'swap'::character varying])::text[]))),
    CONSTRAINT instant_money_vouchers_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'redeemed'::character varying, 'hold'::character varying])::text[])))
);


ALTER TABLE public.instant_money_vouchers OWNER TO postgres;

--
-- Name: instant_money_vouchers_voucher_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.instant_money_vouchers_voucher_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.instant_money_vouchers_voucher_id_seq OWNER TO postgres;

--
-- Name: instant_money_vouchers_voucher_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.instant_money_vouchers_voucher_id_seq OWNED BY public.instant_money_vouchers.voucher_id;


--
-- Name: instant_money_wallets; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.instant_money_wallets (
    wallet_id integer NOT NULL,
    user_id integer NOT NULL,
    balance numeric(20,4) DEFAULT 0.00,
    currency character(3) DEFAULT 'BWP'::bpchar,
    status character varying(50) DEFAULT 'active'::character varying,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.instant_money_wallets OWNER TO postgres;

--
-- Name: instant_money_wallets_wallet_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.instant_money_wallets_wallet_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.instant_money_wallets_wallet_id_seq OWNER TO postgres;

--
-- Name: instant_money_wallets_wallet_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.instant_money_wallets_wallet_id_seq OWNED BY public.instant_money_wallets.wallet_id;


--
-- Name: interbank_clearing_positions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.interbank_clearing_positions (
    id bigint NOT NULL,
    debtor_bank character varying(50),
    creditor_bank character varying(50),
    amount numeric(20,4),
    currency character(3) DEFAULT 'BWP'::bpchar,
    trace_number character varying(64),
    settlement_status character varying(20) DEFAULT 'PENDING'::character varying,
    business_date date DEFAULT CURRENT_DATE
);


ALTER TABLE public.interbank_clearing_positions OWNER TO postgres;

--
-- Name: interbank_clearing_positions_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.interbank_clearing_positions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.interbank_clearing_positions_id_seq OWNER TO postgres;

--
-- Name: interbank_clearing_positions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.interbank_clearing_positions_id_seq OWNED BY public.interbank_clearing_positions.id;


--
-- Name: journals; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.journals (
    journal_id bigint NOT NULL,
    reference character varying(255) NOT NULL,
    description text,
    created_at timestamp without time zone DEFAULT now()
);


ALTER TABLE public.journals OWNER TO postgres;

--
-- Name: journals_journal_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.journals_journal_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.journals_journal_id_seq OWNER TO postgres;

--
-- Name: journals_journal_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.journals_journal_id_seq OWNED BY public.journals.journal_id;


--
-- Name: kyc_profiles; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.kyc_profiles (
    id integer NOT NULL,
    user_id integer NOT NULL,
    kyc_level character varying(20),
    risk_rating character varying(20),
    source_of_funds text NOT NULL,
    pep boolean DEFAULT false,
    sanctions_checked boolean DEFAULT false,
    last_reviewed_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT now(),
    CONSTRAINT kyc_profiles_kyc_level_check CHECK (((kyc_level)::text = ANY ((ARRAY['LOW'::character varying, 'MEDIUM'::character varying, 'HIGH'::character varying])::text[]))),
    CONSTRAINT kyc_profiles_risk_rating_check CHECK (((risk_rating)::text = ANY ((ARRAY['LOW'::character varying, 'MEDIUM'::character varying, 'HIGH'::character varying])::text[])))
);


ALTER TABLE public.kyc_profiles OWNER TO postgres;

--
-- Name: kyc_profiles_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.kyc_profiles_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.kyc_profiles_id_seq OWNER TO postgres;

--
-- Name: kyc_profiles_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.kyc_profiles_id_seq OWNED BY public.kyc_profiles.id;


--
-- Name: ledger_accounts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ledger_accounts (
    id integer NOT NULL,
    account_name character varying(255) NOT NULL,
    account_number character varying(255) NOT NULL,
    account_type character varying(50) NOT NULL,
    balance numeric(20,4) DEFAULT 0.00 NOT NULL,
    currency character varying(10) DEFAULT 'BWP'::character varying NOT NULL,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.ledger_accounts OWNER TO postgres;

--
-- Name: ledger_accounts_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.ledger_accounts_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.ledger_accounts_id_seq OWNER TO postgres;

--
-- Name: ledger_accounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.ledger_accounts_id_seq OWNED BY public.ledger_accounts.id;


--
-- Name: network_authorizations; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.network_authorizations (
    id bigint NOT NULL,
    trace_number character varying(64) NOT NULL,
    role character varying(20),
    counterparty_bank character varying(50) NOT NULL,
    amount numeric(20,4) NOT NULL,
    currency character(3) DEFAULT 'BWP'::bpchar,
    token_hash character varying(255),
    auth_code character varying(20),
    status character varying(30) DEFAULT 'AUTHORIZED'::character varying,
    expiry_time timestamp without time zone,
    used_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT network_authorizations_role_check CHECK (((role)::text = ANY ((ARRAY['ISSUER'::character varying, 'ACQUIRER'::character varying])::text[])))
);


ALTER TABLE public.network_authorizations OWNER TO postgres;

--
-- Name: network_authorizations_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.network_authorizations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.network_authorizations_id_seq OWNER TO postgres;

--
-- Name: network_authorizations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.network_authorizations_id_seq OWNED BY public.network_authorizations.id;


--
-- Name: participants; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.participants (
    participant_id bigint NOT NULL,
    name character varying(100) NOT NULL,
    type character varying(50),
    category character varying(50),
    provider_code character varying(50),
    auth_type character varying(50),
    base_url text,
    system_user_id bigint,
    legal_entity_identifier character varying(50),
    license_number character varying(50),
    settlement_account character varying(50),
    settlement_type character varying(50),
    status character varying(20) DEFAULT 'ACTIVE'::character varying,
    capabilities jsonb,
    resource_endpoints jsonb,
    phone_format jsonb,
    security_config jsonb,
    message_profile jsonb,
    routing_info jsonb,
    metadata jsonb,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.participants OWNER TO postgres;

--
-- Name: participants_participant_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.participants_participant_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.participants_participant_id_seq OWNER TO postgres;

--
-- Name: participants_participant_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.participants_participant_id_seq OWNED BY public.participants.participant_id;


--
-- Name: processed_deposits; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.processed_deposits (
    id integer NOT NULL,
    deposit_ref character varying(100) NOT NULL,
    account_number character varying(50),
    amount numeric(15,2),
    idempotency_key character varying(255),
    processed_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.processed_deposits OWNER TO postgres;

--
-- Name: processed_deposits_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.processed_deposits_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.processed_deposits_id_seq OWNER TO postgres;

--
-- Name: processed_deposits_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.processed_deposits_id_seq OWNED BY public.processed_deposits.id;


--
-- Name: sessions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.sessions (
    session_id integer NOT NULL,
    user_id integer NOT NULL,
    token character varying(255) NOT NULL,
    expires_at timestamp without time zone NOT NULL,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.sessions OWNER TO postgres;

--
-- Name: sessions_session_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.sessions_session_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.sessions_session_id_seq OWNER TO postgres;

--
-- Name: sessions_session_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.sessions_session_id_seq OWNED BY public.sessions.session_id;


--
-- Name: settlement_instructions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.settlement_instructions (
    id integer NOT NULL,
    reference character varying(100) NOT NULL,
    debit_ref character varying(100),
    account_number character varying(50),
    amount numeric(15,2),
    type character varying(20),
    status character varying(50) DEFAULT 'PENDING'::character varying,
    idempotency_key character varying(255),
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    processed_at timestamp without time zone
);


ALTER TABLE public.settlement_instructions OWNER TO postgres;

--
-- Name: settlement_instructions_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.settlement_instructions_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.settlement_instructions_id_seq OWNER TO postgres;

--
-- Name: settlement_instructions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.settlement_instructions_id_seq OWNED BY public.settlement_instructions.id;


--
-- Name: swap_audit; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_audit (
    id integer NOT NULL,
    action_type character varying(50) NOT NULL,
    actor character varying(255),
    reference character varying(255),
    details text,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.swap_audit OWNER TO postgres;

--
-- Name: swap_audit_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_audit_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_audit_id_seq OWNER TO postgres;

--
-- Name: swap_audit_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_audit_id_seq OWNED BY public.swap_audit.id;


--
-- Name: swap_internal_accounts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_internal_accounts (
    id integer NOT NULL,
    account_code character varying(255) NOT NULL,
    purpose character varying(50) NOT NULL,
    balance numeric(15,2) DEFAULT 0.00,
    currency character(3) DEFAULT 'BWP'::bpchar,
    status character varying(50) DEFAULT 'active'::character varying,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.swap_internal_accounts OWNER TO postgres;

--
-- Name: swap_internal_accounts_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_internal_accounts_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_internal_accounts_id_seq OWNER TO postgres;

--
-- Name: swap_internal_accounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_internal_accounts_id_seq OWNED BY public.swap_internal_accounts.id;


--
-- Name: swap_ledger; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_ledger (
    ledger_id integer NOT NULL,
    reference_id character varying(255) NOT NULL,
    debit_account character varying(255) NOT NULL,
    credit_account character varying(255) NOT NULL,
    amount numeric(15,2) NOT NULL,
    currency character(3) DEFAULT 'BWP'::bpchar,
    description text,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    ref_voucher_id integer,
    is_deleted boolean DEFAULT false,
    updated_at timestamp without time zone DEFAULT now() NOT NULL,
    journal_id bigint
);


ALTER TABLE public.swap_ledger OWNER TO postgres;

--
-- Name: swap_ledger_ledger_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_ledger_ledger_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_ledger_ledger_id_seq OWNER TO postgres;

--
-- Name: swap_ledger_ledger_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_ledger_ledger_id_seq OWNED BY public.swap_ledger.ledger_id;


--
-- Name: swap_ledgers; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_ledgers (
    ledger_id bigint NOT NULL,
    swap_reference character varying(255) NOT NULL,
    from_participant character varying(255) NOT NULL,
    to_participant character varying(255) NOT NULL,
    from_type character varying(255) NOT NULL,
    to_type character varying(255) NOT NULL,
    from_account character varying(255),
    to_account character varying(255),
    original_amount numeric(15,2) DEFAULT 0.00 NOT NULL,
    final_amount numeric(15,2) DEFAULT 0.00 NOT NULL,
    currency_code character varying(10) DEFAULT 'BWP'::character varying NOT NULL,
    swap_fee numeric(15,2) DEFAULT 0.00 NOT NULL,
    creation_fee numeric(15,2) DEFAULT 0.00 NOT NULL,
    admin_fee numeric(15,2) DEFAULT 0.00 NOT NULL,
    sms_fee numeric(15,2) DEFAULT 0.00 NOT NULL,
    token character varying(255),
    status character varying(50) DEFAULT 'completed'::character varying NOT NULL,
    reverse_logic boolean DEFAULT false NOT NULL,
    performed_by integer DEFAULT 1 NOT NULL,
    notes text,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE public.swap_ledgers OWNER TO postgres;

--
-- Name: swap_ledgers_ledger_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_ledgers_ledger_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_ledgers_ledger_id_seq OWNER TO postgres;

--
-- Name: swap_ledgers_ledger_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_ledgers_ledger_id_seq OWNED BY public.swap_ledgers.ledger_id;


--
-- Name: swap_linked_banks; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_linked_banks (
    id integer NOT NULL,
    bank_code character varying(50) NOT NULL,
    bank_name character varying(255) NOT NULL,
    api_endpoint character varying(255),
    public_key text,
    status character varying(50) DEFAULT 'active'::character varying,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.swap_linked_banks OWNER TO postgres;

--
-- Name: swap_linked_banks_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_linked_banks_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_linked_banks_id_seq OWNER TO postgres;

--
-- Name: swap_linked_banks_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_linked_banks_id_seq OWNED BY public.swap_linked_banks.id;


--
-- Name: swap_middleman; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_middleman (
    id integer NOT NULL,
    account_number character varying(255) NOT NULL,
    api_key character varying(255) NOT NULL,
    webhook_url character varying(255),
    encryption_key character varying(255),
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.swap_middleman OWNER TO postgres;

--
-- Name: swap_middleman_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_middleman_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_middleman_id_seq OWNER TO postgres;

--
-- Name: swap_middleman_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_middleman_id_seq OWNED BY public.swap_middleman.id;


--
-- Name: swap_requests; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_requests (
    swap_id bigint NOT NULL,
    swap_uuid character varying(100) DEFAULT gen_random_uuid(),
    user_id bigint NOT NULL,
    from_currency character(3) NOT NULL,
    to_currency character(3) NOT NULL,
    amount numeric(20,8) NOT NULL,
    converted_amount numeric(20,8),
    exchange_rate numeric(20,8) DEFAULT 1,
    fee_amount numeric(20,8) DEFAULT 0,
    total_amount numeric(20,8),
    status public.swap_status DEFAULT 'pending'::public.swap_status,
    fraud_check_status public.fraud_status DEFAULT 'unchecked'::public.fraud_status,
    processor_reference character varying(255),
    metadata jsonb DEFAULT '{}'::jsonb,
    completed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.swap_requests OWNER TO postgres;

--
-- Name: swap_requests_swap_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_requests_swap_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_requests_swap_id_seq OWNER TO postgres;

--
-- Name: swap_requests_swap_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_requests_swap_id_seq OWNED BY public.swap_requests.swap_id;


--
-- Name: swap_settings; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_settings (
    id integer NOT NULL,
    setting_key character varying(255) NOT NULL,
    setting_value character varying(255) NOT NULL,
    updated_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE public.swap_settings OWNER TO postgres;

--
-- Name: swap_settings_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_settings_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_settings_id_seq OWNER TO postgres;

--
-- Name: swap_settings_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_settings_id_seq OWNED BY public.swap_settings.id;


--
-- Name: swap_transactions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.swap_transactions (
    id integer NOT NULL,
    middleman_id integer,
    source character varying(255) NOT NULL,
    destination character varying(255),
    type character varying(50) NOT NULL,
    amount numeric(15,2) NOT NULL,
    reference character varying(255),
    status character varying(50) DEFAULT 'pending'::character varying,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.swap_transactions OWNER TO postgres;

--
-- Name: swap_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.swap_transactions_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.swap_transactions_id_seq OWNER TO postgres;

--
-- Name: swap_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.swap_transactions_id_seq OWNED BY public.swap_transactions.id;


--
-- Name: system_settings; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.system_settings (
    setting_key character varying(255) NOT NULL,
    setting_value character varying(255),
    updated_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE public.system_settings OWNER TO postgres;

--
-- Name: transaction_log_view; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.transaction_log_view AS
 SELECT COALESCE(ht.swap_reference, aml.message_id) AS transaction_id,
    ht.hold_reference,
    ht.status AS hold_status,
    ht.placed_at AS hold_placed_at,
    ht.debited_at,
    ht.amount AS hold_amount,
    ht.asset_type,
    p.name AS participant_name,
    p.provider_code,
    p.type AS participant_type,
    aml.message_type,
    aml.success AS api_success,
    aml.http_status_code,
    aml.created_at AS api_called_at,
    aml.endpoint,
    aml.direction
   FROM ((public.hold_transactions ht
     FULL JOIN public.api_message_logs aml ON (((ht.swap_reference)::text = (aml.message_id)::text)))
     LEFT JOIN public.participants p ON ((COALESCE(ht.participant_id, aml.participant_id) = p.participant_id)));


ALTER VIEW public.transaction_log_view OWNER TO postgres;

--
-- Name: transaction_reversals; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.transaction_reversals (
    id integer NOT NULL,
    original_trace character varying(100) NOT NULL,
    reversal_trace character varying(100) NOT NULL,
    reason text,
    reversed_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.transaction_reversals OWNER TO postgres;

--
-- Name: transaction_reversals_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.transaction_reversals_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.transaction_reversals_id_seq OWNER TO postgres;

--
-- Name: transaction_reversals_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.transaction_reversals_id_seq OWNED BY public.transaction_reversals.id;


--
-- Name: transactions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.transactions (
    transaction_id integer NOT NULL,
    user_id integer DEFAULT 0,
    account_id integer DEFAULT 0 NOT NULL,
    from_account character varying(255),
    to_account character varying(255),
    type character varying(50) NOT NULL,
    amount numeric(15,2) DEFAULT 0.00 NOT NULL,
    reference character varying(255),
    description text,
    status character varying(50) DEFAULT 'pending'::character varying NOT NULL,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    swap_fee numeric(15,2) DEFAULT 0.00,
    creation_fee numeric(15,2) DEFAULT 0.00,
    admin_fee numeric(15,2) DEFAULT 0.00,
    sms_fee numeric(15,2) DEFAULT 0.00,
    rounding_adjustment numeric(15,2) DEFAULT 0.00,
    is_deleted boolean DEFAULT false,
    is_large_transaction boolean DEFAULT false,
    is_suspicious boolean DEFAULT false,
    reported_to_regulator boolean DEFAULT false,
    regulator_report_reference character varying(255),
    trace_number character varying(255)
);


ALTER TABLE public.transactions OWNER TO postgres;

--
-- Name: transactions_transaction_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.transactions_transaction_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.transactions_transaction_id_seq OWNER TO postgres;

--
-- Name: transactions_transaction_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.transactions_transaction_id_seq OWNED BY public.transactions.transaction_id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.users (
    user_id integer NOT NULL,
    full_name character varying(255) NOT NULL,
    email character varying(255) NOT NULL,
    password_hash character varying(255) NOT NULL,
    phone character varying(255),
    role character varying(50) DEFAULT 'customer'::character varying,
    status character varying(50) DEFAULT 'active'::character varying,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    password_changed_at timestamp without time zone,
    failed_login_attempts integer DEFAULT 0,
    last_failed_login timestamp without time zone
);


ALTER TABLE public.users OWNER TO postgres;

--
-- Name: users_user_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.users_user_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.users_user_id_seq OWNER TO postgres;

--
-- Name: users_user_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.users_user_id_seq OWNED BY public.users.user_id;


--
-- Name: voucher_cashout_details; Type: TABLE; Schema: public; Owner: swap_admin
--

CREATE TABLE public.voucher_cashout_details (
    id integer NOT NULL,
    voucher_number character varying(255) NOT NULL,
    auth_code character varying(50) NOT NULL,
    qr_code text,
    barcode character varying(255),
    amount numeric(20,4) NOT NULL,
    currency character varying(10) DEFAULT 'BWP'::character varying,
    recipient_phone character varying(50),
    instructions text,
    expires_at timestamp without time zone NOT NULL,
    created_at timestamp without time zone DEFAULT now(),
    redeemed_at timestamp without time zone,
    redeemed_by_user_id integer,
    redeemed_by_atm character varying(100),
    redeemed_by_agent character varying(100)
);


ALTER TABLE public.voucher_cashout_details OWNER TO swap_admin;

--
-- Name: voucher_cashout_details_id_seq; Type: SEQUENCE; Schema: public; Owner: swap_admin
--

CREATE SEQUENCE public.voucher_cashout_details_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.voucher_cashout_details_id_seq OWNER TO swap_admin;

--
-- Name: voucher_cashout_details_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: swap_admin
--

ALTER SEQUENCE public.voucher_cashout_details_id_seq OWNED BY public.voucher_cashout_details.id;


--
-- Name: wallet_locks; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.wallet_locks (
    id bigint NOT NULL,
    wallet_id integer NOT NULL,
    trace_number character varying(64) NOT NULL,
    amount numeric(20,4) NOT NULL,
    status character varying(20) DEFAULT 'LOCKED'::character varying,
    expires_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.wallet_locks OWNER TO postgres;

--
-- Name: wallet_locks_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.wallet_locks_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.wallet_locks_id_seq OWNER TO postgres;

--
-- Name: wallet_locks_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.wallet_locks_id_seq OWNED BY public.wallet_locks.id;


--
-- Name: zurubank_middleman; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.zurubank_middleman (
    id integer NOT NULL,
    account_number character varying(255) NOT NULL,
    api_key character varying(255) NOT NULL,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.zurubank_middleman OWNER TO postgres;

--
-- Name: zurubank_middleman_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.zurubank_middleman_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.zurubank_middleman_id_seq OWNER TO postgres;

--
-- Name: zurubank_middleman_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.zurubank_middleman_id_seq OWNED BY public.zurubank_middleman.id;


--
-- Name: account_freezes freeze_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_freezes ALTER COLUMN freeze_id SET DEFAULT nextval('public.account_freezes_freeze_id_seq'::regclass);


--
-- Name: accounts account_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.accounts ALTER COLUMN account_id SET DEFAULT nextval('public.accounts_account_id_seq'::regclass);


--
-- Name: api_keys id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.api_keys ALTER COLUMN id SET DEFAULT nextval('public.api_keys_id_seq'::regclass);


--
-- Name: api_message_logs log_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.api_message_logs ALTER COLUMN log_id SET DEFAULT nextval('public.api_message_logs_log_id_seq'::regclass);


--
-- Name: atm_dispenses id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.atm_dispenses ALTER COLUMN id SET DEFAULT nextval('public.atm_dispenses_id_seq'::regclass);


--
-- Name: atm_requests atm_request_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.atm_requests ALTER COLUMN atm_request_id SET DEFAULT nextval('public.atm_requests_atm_request_id_seq'::regclass);


--
-- Name: audit_logs id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs ALTER COLUMN id SET DEFAULT nextval('public.audit_logs_id_seq'::regclass);


--
-- Name: cashouts cashout_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.cashouts ALTER COLUMN cashout_id SET DEFAULT nextval('public.cashouts_cashout_id_seq'::regclass);


--
-- Name: central_bank_link id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.central_bank_link ALTER COLUMN id SET DEFAULT nextval('public.central_bank_link_id_seq'::regclass);


--
-- Name: disaster_recovery_tests test_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.disaster_recovery_tests ALTER COLUMN test_id SET DEFAULT nextval('public.disaster_recovery_tests_test_id_seq'::regclass);


--
-- Name: external_banks id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.external_banks ALTER COLUMN id SET DEFAULT nextval('public.external_banks_id_seq'::regclass);


--
-- Name: hold_transactions hold_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.hold_transactions ALTER COLUMN hold_id SET DEFAULT nextval('public.hold_transactions_hold_id_seq'::regclass);


--
-- Name: incoming_pre_advice id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.incoming_pre_advice ALTER COLUMN id SET DEFAULT nextval('public.incoming_pre_advice_id_seq'::regclass);


--
-- Name: instant_money_transactions transaction_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_transactions ALTER COLUMN transaction_id SET DEFAULT nextval('public.instant_money_transactions_transaction_id_seq'::regclass);


--
-- Name: instant_money_transfers transfer_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_transfers ALTER COLUMN transfer_id SET DEFAULT nextval('public.instant_money_transfers_transfer_id_seq'::regclass);


--
-- Name: instant_money_vouchers voucher_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_vouchers ALTER COLUMN voucher_id SET DEFAULT nextval('public.instant_money_vouchers_voucher_id_seq'::regclass);


--
-- Name: instant_money_wallets wallet_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_wallets ALTER COLUMN wallet_id SET DEFAULT nextval('public.instant_money_wallets_wallet_id_seq'::regclass);


--
-- Name: interbank_clearing_positions id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.interbank_clearing_positions ALTER COLUMN id SET DEFAULT nextval('public.interbank_clearing_positions_id_seq'::regclass);


--
-- Name: journals journal_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.journals ALTER COLUMN journal_id SET DEFAULT nextval('public.journals_journal_id_seq'::regclass);


--
-- Name: kyc_profiles id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.kyc_profiles ALTER COLUMN id SET DEFAULT nextval('public.kyc_profiles_id_seq'::regclass);


--
-- Name: ledger_accounts id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ledger_accounts ALTER COLUMN id SET DEFAULT nextval('public.ledger_accounts_id_seq'::regclass);


--
-- Name: network_authorizations id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.network_authorizations ALTER COLUMN id SET DEFAULT nextval('public.network_authorizations_id_seq'::regclass);


--
-- Name: participants participant_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.participants ALTER COLUMN participant_id SET DEFAULT nextval('public.participants_participant_id_seq'::regclass);


--
-- Name: processed_deposits id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.processed_deposits ALTER COLUMN id SET DEFAULT nextval('public.processed_deposits_id_seq'::regclass);


--
-- Name: sessions session_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sessions ALTER COLUMN session_id SET DEFAULT nextval('public.sessions_session_id_seq'::regclass);


--
-- Name: settlement_instructions id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.settlement_instructions ALTER COLUMN id SET DEFAULT nextval('public.settlement_instructions_id_seq'::regclass);


--
-- Name: swap_audit id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_audit ALTER COLUMN id SET DEFAULT nextval('public.swap_audit_id_seq'::regclass);


--
-- Name: swap_internal_accounts id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_internal_accounts ALTER COLUMN id SET DEFAULT nextval('public.swap_internal_accounts_id_seq'::regclass);


--
-- Name: swap_ledger ledger_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_ledger ALTER COLUMN ledger_id SET DEFAULT nextval('public.swap_ledger_ledger_id_seq'::regclass);


--
-- Name: swap_ledgers ledger_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_ledgers ALTER COLUMN ledger_id SET DEFAULT nextval('public.swap_ledgers_ledger_id_seq'::regclass);


--
-- Name: swap_linked_banks id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_linked_banks ALTER COLUMN id SET DEFAULT nextval('public.swap_linked_banks_id_seq'::regclass);


--
-- Name: swap_middleman id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_middleman ALTER COLUMN id SET DEFAULT nextval('public.swap_middleman_id_seq'::regclass);


--
-- Name: swap_requests swap_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_requests ALTER COLUMN swap_id SET DEFAULT nextval('public.swap_requests_swap_id_seq'::regclass);


--
-- Name: swap_settings id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_settings ALTER COLUMN id SET DEFAULT nextval('public.swap_settings_id_seq'::regclass);


--
-- Name: swap_transactions id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_transactions ALTER COLUMN id SET DEFAULT nextval('public.swap_transactions_id_seq'::regclass);


--
-- Name: transaction_reversals id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.transaction_reversals ALTER COLUMN id SET DEFAULT nextval('public.transaction_reversals_id_seq'::regclass);


--
-- Name: transactions transaction_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.transactions ALTER COLUMN transaction_id SET DEFAULT nextval('public.transactions_transaction_id_seq'::regclass);


--
-- Name: users user_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users ALTER COLUMN user_id SET DEFAULT nextval('public.users_user_id_seq'::regclass);


--
-- Name: voucher_cashout_details id; Type: DEFAULT; Schema: public; Owner: swap_admin
--

ALTER TABLE ONLY public.voucher_cashout_details ALTER COLUMN id SET DEFAULT nextval('public.voucher_cashout_details_id_seq'::regclass);


--
-- Name: wallet_locks id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.wallet_locks ALTER COLUMN id SET DEFAULT nextval('public.wallet_locks_id_seq'::regclass);


--
-- Name: zurubank_middleman id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.zurubank_middleman ALTER COLUMN id SET DEFAULT nextval('public.zurubank_middleman_id_seq'::regclass);


--
-- Data for Name: account_freezes; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: accounting_closures; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: accounts; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: api_keys; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: api_message_logs; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: atm_dispenses; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: atm_requests; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: atm_terminals; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: audit_logs; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: cashouts; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: central_bank_link; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: chart_of_accounts; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: data_retention_policies; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: disaster_recovery_tests; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: external_banks; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: hold_transactions; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: idempotency_keys; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: incoming_pre_advice; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: instant_money_transactions; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: instant_money_transfers; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: instant_money_vouchers; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: instant_money_wallets; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: interbank_clearing_positions; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: journals; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: kyc_profiles; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: ledger_accounts; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: network_authorizations; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: participants; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: processed_deposits; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: sessions; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: settlement_instructions; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_audit; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_internal_accounts; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_ledger; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_ledgers; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_linked_banks; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_middleman; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_requests; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_settings; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: swap_transactions; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: system_settings; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: transaction_reversals; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: transactions; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: voucher_cashout_details; Type: TABLE DATA; Schema: public; Owner: swap_admin
--



--
-- Data for Name: wallet_locks; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Data for Name: zurubank_middleman; Type: TABLE DATA; Schema: public; Owner: postgres
--



--
-- Name: account_freezes_freeze_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.account_freezes_freeze_id_seq', 1, false);


--
-- Name: accounts_account_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.accounts_account_id_seq', 10, true);


--
-- Name: api_keys_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.api_keys_id_seq', 4, true);


--
-- Name: api_message_logs_log_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.api_message_logs_log_id_seq', 1, false);


--
-- Name: atm_dispenses_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.atm_dispenses_id_seq', 1, true);


--
-- Name: atm_requests_atm_request_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.atm_requests_atm_request_id_seq', 1, false);


--
-- Name: audit_logs_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.audit_logs_id_seq', 5, true);


--
-- Name: cashouts_cashout_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.cashouts_cashout_id_seq', 13, true);


--
-- Name: central_bank_link_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.central_bank_link_id_seq', 1, false);


--
-- Name: disaster_recovery_tests_test_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.disaster_recovery_tests_test_id_seq', 1, false);


--
-- Name: external_banks_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.external_banks_id_seq', 1, false);


--
-- Name: hold_transactions_hold_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.hold_transactions_hold_id_seq', 1, false);


--
-- Name: incoming_pre_advice_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.incoming_pre_advice_id_seq', 2, true);


--
-- Name: instant_money_transactions_transaction_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.instant_money_transactions_transaction_id_seq', 1, false);


--
-- Name: instant_money_transfers_transfer_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.instant_money_transfers_transfer_id_seq', 1, false);


--
-- Name: instant_money_vouchers_voucher_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.instant_money_vouchers_voucher_id_seq', 38, true);


--
-- Name: instant_money_wallets_wallet_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.instant_money_wallets_wallet_id_seq', 1, false);


--
-- Name: interbank_clearing_positions_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.interbank_clearing_positions_id_seq', 1, true);


--
-- Name: journals_journal_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.journals_journal_id_seq', 11, true);


--
-- Name: kyc_profiles_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.kyc_profiles_id_seq', 1, false);


--
-- Name: ledger_accounts_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.ledger_accounts_id_seq', 5, true);


--
-- Name: network_authorizations_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.network_authorizations_id_seq', 1, false);


--
-- Name: participants_participant_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.participants_participant_id_seq', 39, true);


--
-- Name: processed_deposits_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.processed_deposits_id_seq', 1, true);


--
-- Name: sessions_session_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.sessions_session_id_seq', 3, true);


--
-- Name: settlement_instructions_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.settlement_instructions_id_seq', 25, true);


--
-- Name: swap_audit_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_audit_id_seq', 1, false);


--
-- Name: swap_internal_accounts_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_internal_accounts_id_seq', 1, false);


--
-- Name: swap_ledger_ledger_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_ledger_ledger_id_seq', 17, true);


--
-- Name: swap_ledgers_ledger_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_ledgers_ledger_id_seq', 1, true);


--
-- Name: swap_linked_banks_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_linked_banks_id_seq', 2, true);


--
-- Name: swap_middleman_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_middleman_id_seq', 1, false);


--
-- Name: swap_requests_swap_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_requests_swap_id_seq', 1, false);


--
-- Name: swap_settings_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_settings_id_seq', 1, false);


--
-- Name: swap_transactions_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.swap_transactions_id_seq', 1, false);


--
-- Name: transaction_reversals_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.transaction_reversals_id_seq', 1, false);


--
-- Name: transactions_transaction_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.transactions_transaction_id_seq', 83, true);


--
-- Name: users_user_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.users_user_id_seq', 9, true);


--
-- Name: voucher_cashout_details_id_seq; Type: SEQUENCE SET; Schema: public; Owner: swap_admin
--

SELECT pg_catalog.setval('public.voucher_cashout_details_id_seq', 11, true);


--
-- Name: wallet_locks_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.wallet_locks_id_seq', 1, false);


--
-- Name: zurubank_middleman_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.zurubank_middleman_id_seq', 1, false);


--
-- Name: account_freezes account_freezes_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_freezes
    ADD CONSTRAINT account_freezes_pkey PRIMARY KEY (freeze_id);


--
-- Name: accounting_closures accounting_closures_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.accounting_closures
    ADD CONSTRAINT accounting_closures_pkey PRIMARY KEY (closure_date);


--
-- Name: accounts accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (account_id);


--
-- Name: api_keys api_keys_api_key_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.api_keys
    ADD CONSTRAINT api_keys_api_key_key UNIQUE (api_key);


--
-- Name: api_keys api_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.api_keys
    ADD CONSTRAINT api_keys_pkey PRIMARY KEY (id);


--
-- Name: api_message_logs api_message_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.api_message_logs
    ADD CONSTRAINT api_message_logs_pkey PRIMARY KEY (log_id);


--
-- Name: atm_dispenses atm_dispenses_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.atm_dispenses
    ADD CONSTRAINT atm_dispenses_pkey PRIMARY KEY (id);


--
-- Name: atm_dispenses atm_dispenses_trace_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.atm_dispenses
    ADD CONSTRAINT atm_dispenses_trace_number_key UNIQUE (trace_number);


--
-- Name: atm_requests atm_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.atm_requests
    ADD CONSTRAINT atm_requests_pkey PRIMARY KEY (atm_request_id);


--
-- Name: atm_terminals atm_terminals_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.atm_terminals
    ADD CONSTRAINT atm_terminals_pkey PRIMARY KEY (atm_id);


--
-- Name: audit_logs audit_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (id);


--
-- Name: cashouts cashouts_cashout_reference_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.cashouts
    ADD CONSTRAINT cashouts_cashout_reference_key UNIQUE (cashout_reference);


--
-- Name: cashouts cashouts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.cashouts
    ADD CONSTRAINT cashouts_pkey PRIMARY KEY (cashout_id);


--
-- Name: central_bank_link central_bank_link_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.central_bank_link
    ADD CONSTRAINT central_bank_link_pkey PRIMARY KEY (id);


--
-- Name: chart_of_accounts chart_of_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.chart_of_accounts
    ADD CONSTRAINT chart_of_accounts_pkey PRIMARY KEY (coa_code);


--
-- Name: data_retention_policies data_retention_policies_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.data_retention_policies
    ADD CONSTRAINT data_retention_policies_pkey PRIMARY KEY (entity_name);


--
-- Name: disaster_recovery_tests disaster_recovery_tests_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.disaster_recovery_tests
    ADD CONSTRAINT disaster_recovery_tests_pkey PRIMARY KEY (test_id);


--
-- Name: external_banks external_banks_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.external_banks
    ADD CONSTRAINT external_banks_pkey PRIMARY KEY (id);


--
-- Name: hold_transactions hold_transactions_hold_reference_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.hold_transactions
    ADD CONSTRAINT hold_transactions_hold_reference_key UNIQUE (hold_reference);


--
-- Name: hold_transactions hold_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.hold_transactions
    ADD CONSTRAINT hold_transactions_pkey PRIMARY KEY (hold_id);


--
-- Name: idempotency_keys idempotency_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.idempotency_keys
    ADD CONSTRAINT idempotency_keys_pkey PRIMARY KEY (key_value);


--
-- Name: incoming_pre_advice incoming_pre_advice_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.incoming_pre_advice
    ADD CONSTRAINT incoming_pre_advice_pkey PRIMARY KEY (id);


--
-- Name: incoming_pre_advice incoming_pre_advice_trace_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.incoming_pre_advice
    ADD CONSTRAINT incoming_pre_advice_trace_number_key UNIQUE (trace_number);


--
-- Name: instant_money_transactions instant_money_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_transactions
    ADD CONSTRAINT instant_money_transactions_pkey PRIMARY KEY (transaction_id);


--
-- Name: instant_money_transfers instant_money_transfers_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_transfers
    ADD CONSTRAINT instant_money_transfers_pkey PRIMARY KEY (transfer_id);


--
-- Name: instant_money_vouchers instant_money_vouchers_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_vouchers
    ADD CONSTRAINT instant_money_vouchers_pkey PRIMARY KEY (voucher_id);


--
-- Name: instant_money_wallets instant_money_wallets_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_wallets
    ADD CONSTRAINT instant_money_wallets_pkey PRIMARY KEY (wallet_id);


--
-- Name: interbank_clearing_positions interbank_clearing_positions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.interbank_clearing_positions
    ADD CONSTRAINT interbank_clearing_positions_pkey PRIMARY KEY (id);


--
-- Name: journals journals_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.journals
    ADD CONSTRAINT journals_pkey PRIMARY KEY (journal_id);


--
-- Name: journals journals_reference_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.journals
    ADD CONSTRAINT journals_reference_key UNIQUE (reference);


--
-- Name: kyc_profiles kyc_profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.kyc_profiles
    ADD CONSTRAINT kyc_profiles_pkey PRIMARY KEY (id);


--
-- Name: kyc_profiles kyc_profiles_user_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.kyc_profiles
    ADD CONSTRAINT kyc_profiles_user_id_key UNIQUE (user_id);


--
-- Name: ledger_accounts ledger_accounts_account_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ledger_accounts
    ADD CONSTRAINT ledger_accounts_account_number_key UNIQUE (account_number);


--
-- Name: ledger_accounts ledger_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ledger_accounts
    ADD CONSTRAINT ledger_accounts_pkey PRIMARY KEY (id);


--
-- Name: network_authorizations network_authorizations_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.network_authorizations
    ADD CONSTRAINT network_authorizations_pkey PRIMARY KEY (id);


--
-- Name: network_authorizations network_authorizations_trace_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.network_authorizations
    ADD CONSTRAINT network_authorizations_trace_number_key UNIQUE (trace_number);


--
-- Name: participants participants_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.participants
    ADD CONSTRAINT participants_name_key UNIQUE (name);


--
-- Name: participants participants_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.participants
    ADD CONSTRAINT participants_pkey PRIMARY KEY (participant_id);


--
-- Name: processed_deposits processed_deposits_deposit_ref_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.processed_deposits
    ADD CONSTRAINT processed_deposits_deposit_ref_key UNIQUE (deposit_ref);


--
-- Name: processed_deposits processed_deposits_idempotency_key_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.processed_deposits
    ADD CONSTRAINT processed_deposits_idempotency_key_key UNIQUE (idempotency_key);


--
-- Name: processed_deposits processed_deposits_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.processed_deposits
    ADD CONSTRAINT processed_deposits_pkey PRIMARY KEY (id);


--
-- Name: sessions sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT sessions_pkey PRIMARY KEY (session_id);


--
-- Name: settlement_instructions settlement_instructions_idempotency_key_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.settlement_instructions
    ADD CONSTRAINT settlement_instructions_idempotency_key_key UNIQUE (idempotency_key);


--
-- Name: settlement_instructions settlement_instructions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.settlement_instructions
    ADD CONSTRAINT settlement_instructions_pkey PRIMARY KEY (id);


--
-- Name: settlement_instructions settlement_instructions_reference_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.settlement_instructions
    ADD CONSTRAINT settlement_instructions_reference_key UNIQUE (reference);


--
-- Name: swap_audit swap_audit_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_audit
    ADD CONSTRAINT swap_audit_pkey PRIMARY KEY (id);


--
-- Name: swap_internal_accounts swap_internal_accounts_account_code_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_internal_accounts
    ADD CONSTRAINT swap_internal_accounts_account_code_key UNIQUE (account_code);


--
-- Name: swap_internal_accounts swap_internal_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_internal_accounts
    ADD CONSTRAINT swap_internal_accounts_pkey PRIMARY KEY (id);


--
-- Name: swap_ledger swap_ledger_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_ledger
    ADD CONSTRAINT swap_ledger_pkey PRIMARY KEY (ledger_id);


--
-- Name: swap_ledgers swap_ledgers_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_ledgers
    ADD CONSTRAINT swap_ledgers_pkey PRIMARY KEY (ledger_id);


--
-- Name: swap_ledgers swap_ledgers_swap_reference_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_ledgers
    ADD CONSTRAINT swap_ledgers_swap_reference_key UNIQUE (swap_reference);


--
-- Name: swap_linked_banks swap_linked_banks_bank_code_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_linked_banks
    ADD CONSTRAINT swap_linked_banks_bank_code_key UNIQUE (bank_code);


--
-- Name: swap_linked_banks swap_linked_banks_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_linked_banks
    ADD CONSTRAINT swap_linked_banks_pkey PRIMARY KEY (id);


--
-- Name: swap_middleman swap_middleman_account_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_middleman
    ADD CONSTRAINT swap_middleman_account_number_key UNIQUE (account_number);


--
-- Name: swap_middleman swap_middleman_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_middleman
    ADD CONSTRAINT swap_middleman_pkey PRIMARY KEY (id);


--
-- Name: swap_requests swap_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_requests
    ADD CONSTRAINT swap_requests_pkey PRIMARY KEY (swap_id);


--
-- Name: swap_requests swap_requests_swap_uuid_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_requests
    ADD CONSTRAINT swap_requests_swap_uuid_key UNIQUE (swap_uuid);


--
-- Name: swap_settings swap_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_settings
    ADD CONSTRAINT swap_settings_pkey PRIMARY KEY (id);


--
-- Name: swap_settings swap_settings_setting_key_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_settings
    ADD CONSTRAINT swap_settings_setting_key_key UNIQUE (setting_key);


--
-- Name: swap_transactions swap_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_transactions
    ADD CONSTRAINT swap_transactions_pkey PRIMARY KEY (id);


--
-- Name: system_settings system_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.system_settings
    ADD CONSTRAINT system_settings_pkey PRIMARY KEY (setting_key);


--
-- Name: transaction_reversals transaction_reversals_original_trace_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.transaction_reversals
    ADD CONSTRAINT transaction_reversals_original_trace_key UNIQUE (original_trace);


--
-- Name: transaction_reversals transaction_reversals_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.transaction_reversals
    ADD CONSTRAINT transaction_reversals_pkey PRIMARY KEY (id);


--
-- Name: transaction_reversals transaction_reversals_reversal_trace_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.transaction_reversals
    ADD CONSTRAINT transaction_reversals_reversal_trace_key UNIQUE (reversal_trace);


--
-- Name: transactions transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_pkey PRIMARY KEY (transaction_id);


--
-- Name: accounts uq_accounts_account_number; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT uq_accounts_account_number UNIQUE (account_number);


--
-- Name: users users_email_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_email_key UNIQUE (email);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- Name: voucher_cashout_details voucher_cashout_details_auth_code_key; Type: CONSTRAINT; Schema: public; Owner: swap_admin
--

ALTER TABLE ONLY public.voucher_cashout_details
    ADD CONSTRAINT voucher_cashout_details_auth_code_key UNIQUE (auth_code);


--
-- Name: voucher_cashout_details voucher_cashout_details_pkey; Type: CONSTRAINT; Schema: public; Owner: swap_admin
--

ALTER TABLE ONLY public.voucher_cashout_details
    ADD CONSTRAINT voucher_cashout_details_pkey PRIMARY KEY (id);


--
-- Name: voucher_cashout_details voucher_cashout_details_voucher_number_key; Type: CONSTRAINT; Schema: public; Owner: swap_admin
--

ALTER TABLE ONLY public.voucher_cashout_details
    ADD CONSTRAINT voucher_cashout_details_voucher_number_key UNIQUE (voucher_number);


--
-- Name: wallet_locks wallet_locks_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.wallet_locks
    ADD CONSTRAINT wallet_locks_pkey PRIMARY KEY (id);


--
-- Name: wallet_locks wallet_locks_trace_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.wallet_locks
    ADD CONSTRAINT wallet_locks_trace_number_key UNIQUE (trace_number);


--
-- Name: zurubank_middleman zurubank_middleman_account_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.zurubank_middleman
    ADD CONSTRAINT zurubank_middleman_account_number_key UNIQUE (account_number);


--
-- Name: zurubank_middleman zurubank_middleman_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.zurubank_middleman
    ADD CONSTRAINT zurubank_middleman_pkey PRIMARY KEY (id);


--
-- Name: idx_api_logs_created; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_api_logs_created ON public.api_message_logs USING btree (created_at);


--
-- Name: idx_api_logs_message_id; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_api_logs_message_id ON public.api_message_logs USING btree (message_id);


--
-- Name: idx_api_logs_participant; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_api_logs_participant ON public.api_message_logs USING btree (participant_id);


--
-- Name: idx_api_logs_success; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_api_logs_success ON public.api_message_logs USING btree (success) WHERE (success = false);


--
-- Name: idx_api_logs_type; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_api_logs_type ON public.api_message_logs USING btree (message_type);


--
-- Name: idx_holds_reference; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_holds_reference ON public.hold_transactions USING btree (hold_reference);


--
-- Name: idx_holds_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_holds_status ON public.hold_transactions USING btree (status);


--
-- Name: idx_holds_swap; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_holds_swap ON public.hold_transactions USING btree (swap_reference);


--
-- Name: idx_pre_advice_trace; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_pre_advice_trace ON public.incoming_pre_advice USING btree (trace_number);


--
-- Name: idx_proc_deposits_idem; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_proc_deposits_idem ON public.processed_deposits USING btree (idempotency_key);


--
-- Name: idx_proc_deposits_ref; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_proc_deposits_ref ON public.processed_deposits USING btree (deposit_ref);


--
-- Name: idx_reversals_original; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_reversals_original ON public.transaction_reversals USING btree (original_trace);


--
-- Name: idx_settlement_debit_ref; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_settlement_debit_ref ON public.settlement_instructions USING btree (debit_ref);


--
-- Name: idx_settlement_idem; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_settlement_idem ON public.settlement_instructions USING btree (idempotency_key);


--
-- Name: idx_transactions_account; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_transactions_account ON public.transactions USING btree (account_id);


--
-- Name: idx_transactions_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_transactions_status ON public.transactions USING btree (status);


--
-- Name: idx_transactions_trace; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_transactions_trace ON public.transactions USING btree (trace_number);


--
-- Name: idx_vouchers_number; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_vouchers_number ON public.instant_money_vouchers USING btree (voucher_number);


--
-- Name: swap_ledger no_delete_swap_ledger; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER no_delete_swap_ledger BEFORE DELETE ON public.swap_ledger FOR EACH ROW EXECUTE FUNCTION public.prevent_hard_delete();


--
-- Name: transactions no_delete_transactions; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER no_delete_transactions BEFORE DELETE ON public.transactions FOR EACH ROW EXECUTE FUNCTION public.prevent_hard_delete();


--
-- Name: swap_ledger trg_enforce_journal_balance; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_enforce_journal_balance AFTER INSERT OR UPDATE ON public.swap_ledger FOR EACH ROW EXECUTE FUNCTION public.enforce_balanced_journal();


--
-- Name: hold_transactions update_hold_transactions_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER update_hold_transactions_updated_at BEFORE UPDATE ON public.hold_transactions FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();


--
-- Name: participants update_participants_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER update_participants_updated_at BEFORE UPDATE ON public.participants FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();


--
-- Name: api_message_logs api_message_logs_participant_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.api_message_logs
    ADD CONSTRAINT api_message_logs_participant_id_fkey FOREIGN KEY (participant_id) REFERENCES public.participants(participant_id);


--
-- Name: accounts fk_accounts_user_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT fk_accounts_user_id FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: central_bank_link fk_cbl_bank_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.central_bank_link
    ADD CONSTRAINT fk_cbl_bank_id FOREIGN KEY (bank_id) REFERENCES public.swap_linked_banks(id);


--
-- Name: external_banks fk_eb_user_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.external_banks
    ADD CONSTRAINT fk_eb_user_id FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: account_freezes fk_freezes_account_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_freezes
    ADD CONSTRAINT fk_freezes_account_id FOREIGN KEY (account_id) REFERENCES public.accounts(account_id);


--
-- Name: hold_transactions fk_hold_swap; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.hold_transactions
    ADD CONSTRAINT fk_hold_swap FOREIGN KEY (swap_reference) REFERENCES public.swap_requests(swap_uuid);


--
-- Name: instant_money_transactions fk_imt_wallet_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_transactions
    ADD CONSTRAINT fk_imt_wallet_id FOREIGN KEY (wallet_id) REFERENCES public.instant_money_wallets(wallet_id);


--
-- Name: instant_money_transfers fk_imtf_from_wallet_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_transfers
    ADD CONSTRAINT fk_imtf_from_wallet_id FOREIGN KEY (from_wallet_id) REFERENCES public.instant_money_wallets(wallet_id);


--
-- Name: instant_money_transfers fk_imtf_to_wallet_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_transfers
    ADD CONSTRAINT fk_imtf_to_wallet_id FOREIGN KEY (to_wallet_id) REFERENCES public.instant_money_wallets(wallet_id);


--
-- Name: instant_money_vouchers fk_imv_created_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_vouchers
    ADD CONSTRAINT fk_imv_created_by FOREIGN KEY (created_by) REFERENCES public.users(user_id);


--
-- Name: instant_money_vouchers fk_imv_redeemed_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_vouchers
    ADD CONSTRAINT fk_imv_redeemed_by FOREIGN KEY (redeemed_by) REFERENCES public.users(user_id);


--
-- Name: instant_money_wallets fk_imw_user_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.instant_money_wallets
    ADD CONSTRAINT fk_imw_user_id FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: sessions fk_sessions_user_id; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT fk_sessions_user_id FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: swap_ledger fk_swap_journal; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_ledger
    ADD CONSTRAINT fk_swap_journal FOREIGN KEY (journal_id) REFERENCES public.journals(journal_id);


--
-- Name: hold_transactions hold_transactions_destination_participant_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.hold_transactions
    ADD CONSTRAINT hold_transactions_destination_participant_id_fkey FOREIGN KEY (destination_participant_id) REFERENCES public.participants(participant_id);


--
-- Name: hold_transactions hold_transactions_participant_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.hold_transactions
    ADD CONSTRAINT hold_transactions_participant_id_fkey FOREIGN KEY (participant_id) REFERENCES public.participants(participant_id);


--
-- Name: kyc_profiles kyc_profiles_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.kyc_profiles
    ADD CONSTRAINT kyc_profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: swap_requests swap_requests_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.swap_requests
    ADD CONSTRAINT swap_requests_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- Name: wallet_locks wallet_locks_wallet_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.wallet_locks
    ADD CONSTRAINT wallet_locks_wallet_id_fkey FOREIGN KEY (wallet_id) REFERENCES public.instant_money_wallets(wallet_id);


--
-- PostgreSQL database dump complete
--

\unrestrict 41jcNQgcMZ570icxzyTah7HAghDGMzTAPczlduOECKWsGPCoHQUdWdzufInUvY5

