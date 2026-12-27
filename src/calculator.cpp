#include "calculator.h"

#include <cmath>

namespace
{

// Recursive descent over the usual precedence: + -, * / %, unary sign, ^, functions and brackets
class Parser
{
public:
    explicit Parser(const QString &text)
        : m_text(text)
    {
    }

    std::optional<double> run()
    {
        const double value = sum();
        skipSpaces();
        if (m_failed || m_pos != m_text.size() || !m_calculates || !std::isfinite(value)) {
            return std::nullopt;
        }
        return value;
    }

private:
    static constexpr int kMaxDepth = 64;

    double fail()
    {
        m_failed = true;
        return 0.0;
    }

    void skipSpaces()
    {
        while (m_pos < m_text.size() && m_text.at(m_pos).isSpace()) {
            ++m_pos;
        }
    }

    bool take(char16_t wanted, char16_t alternative = 0)
    {
        skipSpaces();
        if (m_pos < m_text.size()) {
            const char16_t c = m_text.at(m_pos).unicode();
            if (c == wanted || (alternative && c == alternative)) {
                ++m_pos;
                return true;
            }
        }
        return false;
    }

    double sum()
    {
        double value = product();
        while (!m_failed) {
            if (take(u'+')) {
                m_calculates = true;
                value += product();
            } else if (take(u'-', u'\u2212')) {
                m_calculates = true;
                value -= product();
            } else {
                break;
            }
        }
        return value;
    }

    double product()
    {
        double value = signedValue();
        while (!m_failed) {
            if (take(u'*', u'\u00d7')) {
                m_calculates = true;
                value *= signedValue();
            } else if (take(u'/', u'\u00f7')) {
                m_calculates = true;
                value /= signedValue();
            } else {
                break;
            }
        }
        return value;
    }

    double signedValue()
    {
        if (++m_depth > kMaxDepth) {
            return fail();
        }
        double value = 0.0;
        if (take(u'-', u'\u2212')) {
            value = -signedValue();
        } else if (take(u'+')) {
            value = signedValue();
        } else {
            value = power();
        }
        --m_depth;
        return value;
    }

    double power()
    {
        double base = operand();
        while (!m_failed && take(u'%')) {
            m_calculates = true;
            base /= 100.0;
        }
        if (!m_failed && take(u'^')) {
            m_calculates = true;
            return std::pow(base, signedValue());
        }
        return base;
    }

    double operand()
    {
        skipSpaces();
        if (m_pos >= m_text.size()) {
            return fail();
        }
        if (take(u'(')) {
            const double value = sum();
            return take(u')') ? value : fail();
        }
        const QChar c = m_text.at(m_pos);
        if (c.isDigit() || c == u'.' || c == u',') {
            return number();
        }
        return c.isLetter() || c == u'\u221a' ? named() : fail();
    }

    double number()
    {
        QString digits;
        bool hasPoint = false;
        while (m_pos < m_text.size()) {
            const QChar c = m_text.at(m_pos);
            if (c >= u'0' && c <= u'9') {
                digits.append(c);
            } else if ((c == u'.' || c == u',') && !hasPoint) {
                hasPoint = true;
                digits.append(u'.');
            } else {
                break;
            }
            ++m_pos;
        }
        bool ok = false;
        const double value = digits.toDouble(&ok);
        return ok ? value : fail();
    }

    double named()
    {
        QString name;
        if (m_text.at(m_pos) == u'\u221a') {
            name = QStringLiteral("sqrt");
            ++m_pos;
        } else {
            while (m_pos < m_text.size() && m_text.at(m_pos).isLetter()) {
                name.append(m_text.at(m_pos++).toLower());
            }
        }
        if (name == QLatin1String("pi")) {
            return M_PI;
        }
        if (name == QLatin1String("e")) {
            return M_E;
        }

        using Function = double (*)(double);
        static constexpr struct {
            const char *name;
            Function run;
        } functions[] = {
            {"sqrt", [](double v) { return std::sqrt(v); }},
            {"abs", [](double v) { return std::fabs(v); }},
            {"sin", [](double v) { return std::sin(v); }},
            {"cos", [](double v) { return std::cos(v); }},
            {"tan", [](double v) { return std::tan(v); }},
            {"ln", [](double v) { return std::log(v); }},
            {"log", [](double v) { return std::log10(v); }},
            {"exp", [](double v) { return std::exp(v); }},
            {"round", [](double v) { return std::round(v); }},
        };
        for (const auto &function : functions) {
            if (name == QLatin1String(function.name)) {
                if (++m_depth > kMaxDepth) {
                    return fail();
                }
                const double argument = operand();
                --m_depth;
                m_calculates = true;
                return m_failed ? 0.0 : function.run(argument);
            }
        }
        return fail();
    }

    const QString m_text;
    qsizetype m_pos = 0;
    int m_depth = 0;
    bool m_failed = false;
    bool m_calculates = false; // a lone number is not worth a result
};

} // namespace

std::optional<double> Calculator::evaluate(const QString &input)
{
    QString text = input.trimmed();
    if (text.startsWith(u'=')) {
        text.remove(0, 1);
    }
    if (text.isEmpty() || text.size() > 200) {
        return std::nullopt;
    }
    return Parser(text).run();
}

QString Calculator::format(double value)
{
    if (value == 0.0) {
        return QStringLiteral("0"); // never "-0"
    }
    return QString::number(value, 'g', 12);
}
