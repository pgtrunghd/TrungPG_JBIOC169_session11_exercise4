-- Bảng tài khoản
CREATE TABLE accounts (
    account_id    SERIAL PRIMARY KEY,
    customer_name VARCHAR(100),
    balance       NUMERIC(12,2) CHECK (balance >= 0)  -- KHÔNG CHO PHÉP ÂM TIỀN
);

-- Bảng lịch sử giao dịch
CREATE TABLE transactions (
    trans_id   SERIAL PRIMARY KEY,
    account_id INT REFERENCES accounts(account_id),    -- Khóa ngoại
    amount     NUMERIC(12,2),
    trans_type VARCHAR(20),                            -- 'WITHDRAW'
    created_at TIMESTAMP DEFAULT NOW()
);

-- Dữ liệu mẫu
INSERT INTO accounts (customer_name, balance) VALUES
    ('Nguyen Van A', 1000.00),
    ('Tran Thi B',   500.00);

CREATE OR REPLACE PROCEDURE withdraw(
    p_account_id     INT,
    p_amount         NUMERIC,
    p_log_account_id INT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_balance NUMERIC;
    v_log_id  INT;
BEGIN
    v_log_id := COALESCE(p_log_account_id, p_account_id);

    -- Bước 1: kiểm tra số dư (khóa dòng)
    SELECT balance INTO v_balance
    FROM accounts
    WHERE account_id = p_account_id
    FOR UPDATE;

    -- Tài khoản không tồn tại -> ROLLBACK
    IF v_balance IS NULL THEN
        ROLLBACK;
        RAISE NOTICE 'ROLLBACK: Tai khoan % khong ton tai', p_account_id;
        RETURN;
    END IF;

    -- Không đủ tiền -> ROLLBACK
    IF v_balance < p_amount THEN
        ROLLBACK;
        RAISE NOTICE 'ROLLBACK: So du khong du (hien co %, can %)', v_balance, p_amount;
        RETURN;
    END IF;

    -- Bước 2: trừ số dư
    UPDATE accounts
    SET balance = balance - p_amount
    WHERE account_id = p_account_id;

    -- Bước 3: ghi log
    INSERT INTO transactions (account_id, amount, trans_type)
    VALUES (v_log_id, p_amount, 'WITHDRAW');

    -- Tất cả thành công -> COMMIT
    COMMIT;
    RAISE NOTICE 'COMMIT: rut thanh cong % tu tai khoan %', p_amount, p_account_id;
END;
$$;


-- ============================================================
-- 3. CHẠY THỬ
-- ============================================================

-- 3.1. Rút tiền THÀNH CÔNG -> COMMIT (rút 200 từ tài khoản 1)
CALL withdraw(1, 200.00);
SELECT * FROM accounts     WHERE account_id = 1;   -- balance = 800.00
SELECT * FROM transactions WHERE account_id = 1;   -- có 1 bản ghi log

-- 3.2. MÔ PHỎNG LỖI: cố ý nhập sai account_id (999) trong bảng transactions
--      -> bước ghi log thất bại -> ROLLBACK
--      -> chứng minh số dư KHÔNG thay đổi
SELECT balance AS balance_before FROM accounts WHERE account_id = 1;
CALL withdraw(1, 300.00, 999);
SELECT balance AS balance_after  FROM accounts WHERE account_id = 1;  -- vẫn 800.00

-- 3.3. Trường hợp không đủ số dư -> ROLLBACK
CALL withdraw(2, 999999.00);
SELECT balance FROM accounts WHERE account_id = 2;   -- vẫn 500.00


-- ============================================================
-- 4. KIỂM TRA TÍNH TOÀN VẸN DỮ LIỆU
--    Mỗi bản ghi trong transactions tương ứng đúng 1 thay đổi balance
-- ============================================================

-- Tổng số tiền đã rút theo từng tài khoản (từ log) + số lần giao dịch
SELECT a.account_id,
       a.customer_name,
       a.balance AS current_balance,
       COALESCE(SUM(t.amount), 0) AS total_withdrawn,
       COUNT(t.trans_id)          AS num_transactions
FROM accounts a
LEFT JOIN transactions t
       ON t.account_id = a.account_id
      AND t.trans_type = 'WITHDRAW'
GROUP BY a.account_id, a.customer_name, a.balance
ORDER BY a.account_id;

-- Không được tồn tại bản ghi log nào trỏ tới tài khoản không hợp lệ
-- (truy vấn này phải trả về 0 dòng nếu dữ liệu toàn vẹn)
SELECT t.*
FROM transactions t
LEFT JOIN accounts a ON a.account_id = t.account_id
WHERE a.account_id IS NULL;