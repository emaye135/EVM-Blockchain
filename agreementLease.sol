// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @notice Minimal ERC-20 interface (USDC / USDT / DAI style stablecoins).
interface IERC20Min {
    function decimals() external view returns (uint8);
}

/**
 * @title MonthlyPaymentAgreement
 * @notice Agreement between a payer and a payee.
 *  - The payer owes `monthlyAmount` on the 1st of each month (UTC) for 12 months.
 *  - If an installment is not paid within 3 days after its due date, a flat
 *    $40.00 late fee is added to that installment.
 *  - Payments are made in an ERC-20 stablecoin so that "$" amounts are meaningful.
 *    The payer must first call `approve(thisContract, amount)` on the token.
 *  - Funds go straight from the payer to the payee; the contract never holds funds.
 *
 * NOTE: This is a payment-tracking/enforcement tool, not legal advice. Have a
 * lawyer review it, and audit the code before using it with real money.
 */
contract MonthlyPaymentAgreement {
    // ---------------------------------------------------------------------
    // Constants
    // ---------------------------------------------------------------------
    uint256 public constant NUM_PAYMENTS = 12;
    uint256 public constant GRACE_PERIOD = 3 days;
    uint256 public constant LATE_FEE_USD = 40; // whole dollars

    // ---------------------------------------------------------------------
    // Immutable agreement terms
    // ---------------------------------------------------------------------
    address public immutable payer;
    address public immutable payee;
    address public immutable token;        // stablecoin used for payment
    uint256 public immutable monthlyAmount; // in token base units (e.g. 6 decimals for USDC)
    uint256 public immutable lateFee;       // $40.00 in token base units

    // ---------------------------------------------------------------------
    // State
    // ---------------------------------------------------------------------
    struct Installment {
        uint64 dueDate;     // 1st of the month, 00:00:00 UTC
        bool paid;
        uint64 paidAt;
        uint128 amountPaid; // includes late fee if any
        bool lateFeeApplied;
    }

    Installment[NUM_PAYMENTS] private _installments;
    uint256 public nextInstallment; // index of the next unpaid installment (0..12)
    uint256 public totalLateFeesPaid;

    // ---------------------------------------------------------------------
    // Events
    // ---------------------------------------------------------------------
    event AgreementCreated(address indexed payer, address indexed payee, address token, uint256 monthlyAmount, uint64 firstDueDate);
    event PaymentMade(uint256 indexed installment, address indexed payer, uint256 rentPaid, uint256 lateFeePaid, uint256 timestamp);
    event AgreementCompleted(uint256 timestamp);

    // ---------------------------------------------------------------------
    // Errors
    // ---------------------------------------------------------------------
    error OnlyPayer();
    error AllPaid();
    error InvalidParams();
    error TransferFailed();

    /**
     * @param _payer         Address that owes the monthly payments.
     * @param _payee         Address that receives the payments.
     * @param _token         ERC-20 stablecoin address (e.g. USDC).
     * @param _monthlyAmountWholeUnits Monthly payment in whole dollars (e.g. 1500 = $1,500.00).
     * @param _firstYear     Year of the first due date (e.g. 2027).
     * @param _firstMonth    Month of the first due date (1-12). Due dates are the 1st of each month.
     */
    constructor(
        address _payer,
        address _payee,
        address _token,
        uint256 _monthlyAmountWholeUnits,
        uint256 _firstYear,
        uint256 _firstMonth
    ) {
        if (
            _payer == address(0) || _payee == address(0) || _payer == _payee ||
            _token == address(0) || _monthlyAmountWholeUnits == 0 ||
            _firstMonth < 1 || _firstMonth > 12 || _firstYear < 1970
        ) revert InvalidParams();

        payer = _payer;
        payee = _payee;
        token = _token;

        uint256 unit = 10 ** uint256(IERC20Min(_token).decimals());
        monthlyAmount = _monthlyAmountWholeUnits * unit;
        lateFee = LATE_FEE_USD * unit;

        // Build the 12 due dates (1st of each month, 00:00 UTC).
        uint256 y = _firstYear;
        uint256 m = _firstMonth;
        for (uint256 i = 0; i < NUM_PAYMENTS; i++) {
            _installments[i].dueDate = uint64(_timestampFromDate(y, m, 1));
            m++;
            if (m > 12) { m = 1; y++; }
        }

        emit AgreementCreated(_payer, _payee, _token, monthlyAmount, _installments[0].dueDate);
    }

    // ---------------------------------------------------------------------
    // Core logic
    // ---------------------------------------------------------------------

    /// @notice Pay the next outstanding installment (plus late fee if applicable).
    ///         The payer must have approved this contract for at least `amountDueNow()`.
    function pay() external {
        if (msg.sender != payer) revert OnlyPayer();
        if (nextInstallment >= NUM_PAYMENTS) revert AllPaid();

        uint256 idx = nextInstallment;
        Installment storage inst = _installments[idx];

        uint256 fee = isLate(idx) ? lateFee : 0;
        uint256 total = monthlyAmount + fee;

        // Effects first
        inst.paid = true;
        inst.paidAt = uint64(block.timestamp);
        inst.amountPaid = uint128(total);
        inst.lateFeeApplied = fee > 0;
        nextInstallment = idx + 1;
        totalLateFeesPaid += fee;

        // Interaction: pull from payer straight to payee
        _safeTransferFrom(token, payer, payee, total);

        emit PaymentMade(idx, msg.sender, monthlyAmount, fee, block.timestamp);
        if (nextInstallment == NUM_PAYMENTS) emit AgreementCompleted(block.timestamp);
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    /// @notice True if installment `idx` is unpaid and more than 3 days past its due date,
    ///         or was paid after the grace period.
    function isLate(uint256 idx) public view returns (bool) {
        require(idx < NUM_PAYMENTS, "bad index");
        Installment storage inst = _installments[idx];
        uint256 deadline = uint256(inst.dueDate) + GRACE_PERIOD;
        uint256 ref = inst.paid ? inst.paidAt : block.timestamp;
        return ref > deadline;
    }

    /// @notice Amount (rent + any late fee) the payer must pay right now for the next installment.
    function amountDueNow() external view returns (uint256) {
        if (nextInstallment >= NUM_PAYMENTS) return 0;
        return monthlyAmount + (isLate(nextInstallment) ? lateFee : 0);
    }

    /// @notice Details of an installment.
    function getInstallment(uint256 idx) external view returns (
        uint64 dueDate, uint64 lateAfter, bool paid, uint64 paidAt, uint256 amountPaid, bool lateFeeApplied
    ) {
        require(idx < NUM_PAYMENTS, "bad index");
        Installment storage i = _installments[idx];
        return (i.dueDate, i.dueDate + uint64(GRACE_PERIOD), i.paid, i.paidAt, i.amountPaid, i.lateFeeApplied);
    }

    function isComplete() external view returns (bool) {
        return nextInstallment >= NUM_PAYMENTS;
    }

    // ---------------------------------------------------------------------
    // Internal helpers
    // ---------------------------------------------------------------------

    /// @dev Handles tokens that return nothing (USDT) or a bool (USDC, DAI).
    function _safeTransferFrom(address _token, address from, address to, uint256 amount) private {
        (bool ok, bytes memory data) = _token.call(
            abi.encodeWithSelector(0x23b872dd, from, to, amount) // transferFrom(address,address,uint256)
        );
        if (!ok || (data.length != 0 && !abi.decode(data, (bool)))) revert TransferFailed();
    }

    /// @dev Days-from-civil algorithm (Howard Hinnant) -> unix timestamp at 00:00 UTC.
    function _timestampFromDate(uint256 year, uint256 month, uint256 day) private pure returns (uint256) {
        int256 _year = int256(year);
        int256 _month = int256(month);
        int256 _day = int256(day);

        int256 y = _month <= 2 ? _year - 1 : _year;
        int256 era = (y >= 0 ? y : y - 399) / 400;
        int256 yoe = y - era * 400;
        int256 mp = (_month + 9) % 12;
        int256 doy = (153 * mp + 2) / 5 + _day - 1;
        int256 doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
        int256 daysSinceEpoch = era * 146097 + doe - 719468;

        return uint256(daysSinceEpoch) * 1 days;
    }
}
