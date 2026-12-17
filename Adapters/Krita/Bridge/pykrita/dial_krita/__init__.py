# SPDX-License-Identifier: MIT

from krita import Krita

from .extension import DialKritaExtension


Krita.instance().addExtension(DialKritaExtension(Krita.instance()))
