#pragma once

#include <QString>

#include <optional>

namespace Calculator
{

// Result of an arithmetic expression such as "2*(3+4,5)^2" or "sqrt(2)". Empty for anything that is
// not clearly a calculation, so that ordinary search words are never taken for one.
std::optional<double> evaluate(const QString &input);
QString format(double value);

} // namespace Calculator
