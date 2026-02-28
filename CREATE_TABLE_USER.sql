-- ==========================================
-- 0. เตรียม Extension สำหรับ UUID
-- ==========================================
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ล้างตารางเก่าเพื่อป้องกันการซ้ำซ้อน (เรียงตามลำดับ FK)
DROP TABLE IF EXISTS user_activity_logs CASCADE;
DROP TABLE IF EXISTS user_access_logs CASCADE;
DROP TABLE IF EXISTS system_parameters CASCADE;
DROP TABLE IF EXISTS user_group_permissions CASCADE;
DROP TABLE IF EXISTS user_permissions CASCADE;
DROP TABLE IF EXISTS users CASCADE;
DROP TABLE IF EXISTS user_groups CASCADE;

-- ==========================================
-- 1. ตารางกลุ่มผู้ใช้ (user_groups)
-- ==========================================
CREATE TABLE user_groups (
    group_id SERIAL PRIMARY KEY,
    group_name VARCHAR(50) UNIQUE NOT NULL,
    description TEXT,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- 2. ตารางผู้ใช้ (users)
-- ระบบรองรับ Login status, Session, Lockout และ Timeout
-- ==========================================
CREATE TABLE users (
    user_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    username VARCHAR(50) UNIQUE NOT NULL,
    email VARCHAR(100) UNIQUE NOT NULL,
    password_hash TEXT NOT NULL,
    group_id INT REFERENCES user_groups(group_id) ON DELETE SET NULL,
    
    -- สถานะบัญชีและการออนไลน์
    is_active BOOLEAN DEFAULT TRUE,
    status VARCHAR(20) DEFAULT 'ACTIVE', -- 'ACTIVE', 'LOCKED', 'DISABLED'
    is_logged_in BOOLEAN DEFAULT FALSE,
    session_key TEXT,                     -- เก็บ Session ID ปัจจุบัน
    
    -- ข้อมูลความปลอดภัย (Brute Force Protection)
    login_attempts INT DEFAULT 0,
    lock_until TIMESTAMPTZ,
    
    -- ข้อมูลเวลา (ใช้ตรวจสอบ Session Timeout ร่วมกับ Parameters)
    last_login TIMESTAMPTZ,
    last_logout TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- 3. ตารางรายการสิทธิ์ (user_permissions)
-- ==========================================
CREATE TABLE user_permissions (
    permission_id SERIAL PRIMARY KEY,
    permission_key VARCHAR(100) UNIQUE NOT NULL, -- เช่น 'sys.user.edit'
    permission_name VARCHAR(100) NOT NULL,
    description TEXT
);

-- ==========================================
-- 4. ตารางเชื่อมสิทธิ์ให้กลุ่ม (user_group_permissions)
-- ==========================================
CREATE TABLE user_group_permissions (
    group_id INT REFERENCES user_groups(group_id) ON DELETE CASCADE,
    permission_id INT REFERENCES user_permissions(permission_id) ON DELETE CASCADE,
    PRIMARY KEY (group_id, permission_id)
);

-- ==========================================
-- 5. ตารางพารามิเตอร์ระบบ (system_parameters)
-- ==========================================
CREATE TABLE system_parameters (
    param_id SERIAL PRIMARY KEY,
    param_key VARCHAR(100) UNIQUE NOT NULL,
    param_value TEXT NOT NULL,
    value_type VARCHAR(20) DEFAULT 'INT', -- 'INT', 'STRING', 'BOOL'
    description TEXT,
    updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- 6. ตารางประวัติการเข้าใช้งาน (user_access_logs)
-- ==========================================
CREATE TABLE user_access_logs (
    access_id BIGSERIAL PRIMARY KEY,
    user_id UUID REFERENCES users(user_id) ON DELETE CASCADE,
    action_type VARCHAR(50), -- 'LOGIN_SUCCESS', 'LOGIN_FAILED', 'LOGOUT', 'LOCKOUT'
    ip_address VARCHAR(45),
    user_agent TEXT,
    session_id TEXT,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- 7. ตารางประวัติกิจกรรม (user_activity_logs)
-- เก็บประวัติการแก้ไขข้อมูล/สิทธิ์ โดยใช้ JSONB
-- ==========================================
CREATE TABLE user_activity_logs (
    activity_id BIGSERIAL PRIMARY KEY,
    actor_id UUID REFERENCES users(user_id) ON DELETE SET NULL, -- ใครเป็นคนทำ
    action_type VARCHAR(50), -- 'CHANGE_PERMISSION', 'UPDATE_USER_STATUS'
    target_table VARCHAR(50),
    target_id UUID,
    old_value JSONB,
    new_value JSONB,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- 8. การเพิ่มข้อมูลเบื้องต้น (Initial Seed Data)
-- ==========================================

INSERT INTO user_groups (group_name, description) VALUES ('ADMINISTRATOR', 'Super user');
INSERT INTO user_groups (group_name, description) VALUES ('SECURITY', 'IT Security');
INSERT INTO user_groups (group_name, description) VALUES ('ANALYZE', 'Analyst');
INSERT INTO user_groups (group_name, description) VALUES ('RETAIL', 'Retail & Branch Support Officer');


INSERT INTO system_parameters (param_key, param_value, description) VALUES 
('MAX_LOGIN_ATTEMPTS', '5', 'จำนวนครั้งที่กรอกผิดก่อนล็อก'),
('LOCKOUT_DURATION_MIN', '30', 'เวลาที่ล็อกบัญชี (นาที)'),
('SESSION_TIMEOUT_SEC', '3600', 'เวลาที่เซสชันหมดอายุ (วินาที)')
('MAX_DEVICE_SESSIONS', '3','จำกัดจำนวน device สูงสุด');

-- สร้าง Index เพื่อความเร็วในการตรวจสอบ Login และ Session
CREATE INDEX idx_users_login ON users(username, status) WHERE is_active = TRUE;
CREATE INDEX idx_users_session_check ON users(user_id, session_key) WHERE is_logged_in = TRUE;