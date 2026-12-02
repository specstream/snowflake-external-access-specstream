USE ROLE accountadmin;

-- The linter (SQLFluff 4.5) has no grammar for this statement yet, hence the noqa.
CREATE OR REPLACE EXTERNAL ACCESS INTEGRATION specstream_access -- noqa: PRS
ALLOWED_NETWORK_RULES = (specstream.web.specstream_api_rule)
ALLOWED_AUTHENTICATION_SECRETS = (specstream.web.specstream_api_key)
ENABLED = TRUE;

-- Let the role that writes the functions use the integration and read the secret.
GRANT USAGE ON INTEGRATION specstream_access TO ROLE sysadmin;
GRANT USAGE ON DATABASE specstream TO ROLE sysadmin;
GRANT ALL ON SCHEMA specstream.web TO ROLE sysadmin;
GRANT READ ON SECRET specstream.web.specstream_api_key TO ROLE sysadmin;
