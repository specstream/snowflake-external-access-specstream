-- Run as ACCOUNTADMIN, or a role with CREATE NETWORK RULE, CREATE SECRET and CREATE INTEGRATION.
USE ROLE accountadmin;
CREATE DATABASE IF NOT EXISTS specstream;
CREATE SCHEMA IF NOT EXISTS specstream.web;
USE SCHEMA specstream.web;

-- The only host the functions may reach.
CREATE OR REPLACE NETWORK RULE specstream_api_rule
MODE = EGRESS
TYPE = HOST_PORT
VALUE_LIST = ('api.specstream.ai');

-- Paste your key from https://specstream.ai/workspace (Agents & API). It stays in Snowflake.
CREATE OR REPLACE SECRET specstream_api_key
TYPE = GENERIC_STRING
SECRET_STRING = 'paste-your-specstream-key-here';
