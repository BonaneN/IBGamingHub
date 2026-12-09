"""Income model: ridge regression on weekday, trend and month-end, refitted from scratch on every run.

Pure functions over {yyyy-mm-dd: income}. Money is handled in thousands of RWF inside the fit.
"""
import math
from dataclasses import dataclass
from datetime import date, timedelta

import numpy as np

MIN_TRAIN_DAYS = 21      # days of income needed before any prediction is made
SCORE_DAYS = 14          # past predictions checked to judge accuracy
TRUST_ACCURACY = 0.75    # accuracy (1 - weighted miss) the daily predictions must reach before months unlock
RIDGE = 0.5


def d(s: str) -> date:
    return date.fromisoformat(s)


def plus(s: str, n: int) -> str:
    return (d(s) + timedelta(days=n)).isoformat()


def span(a: str, b: str) -> int:
    return (d(b) - d(a)).days


def _wd(s: str) -> int:
    return (d(s).weekday() + 1) % 7  # Sunday = 0


def _features(day: str, first: str) -> np.ndarray:
    x = d(day)
    last = (date(x.year + (x.month == 12), x.month % 12 + 1, 1) - timedelta(days=1)).day
    wd = _wd(day)
    return np.array([1.0, *[1.0 if wd == i else 0.0 for i in range(1, 7)], span(first, day) / 100, 1.0 if x.day > last - 7 else 0.0])


@dataclass
class Model:
    w: np.ndarray
    first: str
    rate: list[float]   # share of each weekday that normally has an income entry
    sigma: float        # typical daily miss, in thousands

    def day(self, day: str) -> float:
        """Expected income for one day, in RWF."""
        p = float(self.w @ _features(day, self.first)) * self.rate[_wd(day)]
        return max(p, 0.0) * 1000


def train(income: dict[str, int], before: str) -> Model | None:
    """Fit on every entered day strictly before [before]."""
    days = sorted(k for k, v in income.items() if k < before and v >= 0)
    if len(days) < MIN_TRAIN_DAYS:
        return None
    first = days[0]
    x = np.array([_features(k, first) for k in days])
    y = np.array([income[k] / 1000 for k in days])
    pen = np.eye(x.shape[1]) * RIDGE
    pen[0, 0] = 0  # the intercept is not penalised
    try:
        w = np.linalg.solve(x.T @ x + pen, x.T @ y)
    except np.linalg.LinAlgError:
        return None
    sigma = math.sqrt(float(np.mean((x @ w - y) ** 2)))
    total, seen = [0] * 7, [0] * 7
    for i in range(span(first, plus(before, -1)) + 1):
        total[_wd(plus(first, i))] += 1
    for k in days:
        seen[_wd(k)] += 1
    rate = [1.0 if total[i] == 0 else min(1.0, seen[i] / total[i]) for i in range(7)]
    return Model(w, first, rate, sigma)


def accuracy(pairs: list[tuple[int, int]]) -> float | None:
    """1 minus the weighted miss: total |predicted - actual| over total actual. 1.0 is perfect."""
    actual = sum(a for _, a in pairs)
    if not pairs or actual <= 0:
        return None
    return max(0.0, 1 - sum(abs(p - a) for p, a in pairs) / actual)


def backtest_days(income: dict[str, int], count: int = 30) -> list[dict]:
    """Walk forward: for each of the last [count] days, train only on the days before it and predict it.

    A day with no entry counts as 0, up to the last day that has data (a closed day is a miss if we expected money).
    """
    if not income:
        return []
    last = max(income)
    first = min(income)
    out = []
    for i in range(span(first, last), -1, -1):
        day = plus(first, i)
        if len(out) >= count:
            break
        m = train(income, day)
        if m is None:
            break
        out.append({"date": day, "predicted": round(m.day(day)), "actual": income.get(day, 0)})
    return list(reversed(out))


def next_days(income: dict[str, int], today: str, n: int = 7) -> list[dict]:
    m = train(income, plus(today, 1))
    if m is None:
        return []
    band = round(m.sigma * 1000)
    return [{"date": plus(today, i + 1), "predicted": round(m.day(plus(today, i + 1))),
             "low": max(0, round(m.day(plus(today, i + 1))) - band), "high": round(m.day(plus(today, i + 1))) + band} for i in range(n)]


def month_outlook(income: dict[str, int], today: str) -> dict | None:
    """What this month's income is expected to total: what is in so far plus the model's days still to come."""
    m = train(income, plus(today, 1))
    if m is None:
        return None
    ym = today[:7]
    so_far = sum(v for k, v in income.items() if k.startswith(ym) and k <= today)
    nxt = d(today).replace(day=1)
    nxt = date(nxt.year + (nxt.month == 12), nxt.month % 12 + 1, 1).isoformat()
    rest, n = 0.0, 0
    day = plus(today, 1)
    while day < nxt:
        rest += m.day(day)
        n += 1
        day = plus(day, 1)
    if today not in income:  # today is still to come in
        rest += m.day(today)
        n += 1
    expected = so_far + round(rest)
    band = round(m.sigma * 1000 * math.sqrt(max(n, 1)))
    return {"month": ym, "soFar": so_far, "expected": expected, "low": max(so_far, expected - band), "high": expected + band, "daysLeft": n}


def stage(days: int, acc: float | None, scored: int) -> str:
    if days < MIN_TRAIN_DAYS:
        return "collecting"
    if acc is None or scored < SCORE_DAYS:
        return "learning"
    return "daily_ready" if acc >= TRUST_ACCURACY else "daily_checking"
