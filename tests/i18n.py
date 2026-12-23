"""Plasma gives QML its translation functions; here they only fill in the
arguments. Set translations() as the context object of the page's engine,
and keep it."""


def fmt(v):
    if isinstance(v, float) and v.is_integer():
        v = int(v)
    return str(v)


def subst(text, args):
    for i in range(len(args), 0, -1):
        text = text.replace("%" + str(i), fmt(args[i - 1]))
    return text


def translations():
    from PySide6.QtCore import QObject, Slot

    class I18n(QObject):
        @Slot(str, str, result=str)
        @Slot(str, str, "QVariant", result=str)
        @Slot(str, str, "QVariant", "QVariant", result=str)
        @Slot(str, str, "QVariant", "QVariant", "QVariant", result=str)
        def i18nd(self, domain, text, *args):
            return subst(text, args)

        @Slot(str, str, str, result=str)
        @Slot(str, str, str, "QVariant", result=str)
        @Slot(str, str, str, "QVariant", "QVariant", result=str)
        def i18ndc(self, domain, context, text, *args):
            return subst(text, args)

        # For KDE's own controls: Frameworks 6.13's ColorButton.
        @Slot(str, str, result=str)
        @Slot(str, str, "QVariant", result=str)
        def i18nc(self, context, text, *args):
            return subst(text, args)

        @Slot(str, str, str, "QVariant", result=str)
        @Slot(str, str, str, "QVariant", "QVariant", result=str)
        def i18ndp(self, domain, singular, plural, n, *args):
            return subst(singular if int(n) == 1 else plural, (n,) + args)

    return I18n()
