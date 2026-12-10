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
