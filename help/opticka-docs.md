---
title: "Opticka Documentation"
subtitle: "A MATLAB/Psychtoolbox Experiment Framework"
author:
  - name: "Ian Max Andolina"
date: "2026"
edition: "Version 3.00.01"
toc: true
toc-depth: 2
number-sections: true
colorlinks: true
papersize: a4
fontsize: 12pt
theme: modern # classic, modern, fancy, obook, orly, pretty
series: "Opticka"
institution: "CEBSIT, CAS"
logo: "opticka-clear.png"
cover: "opticka-clear.png"
version-usage: "Opticka documentation, GNU LGPL v3."
doindex: false
lang: en-GB
querverweis: # cross-ref pandoc plugin
  labels: ['html','plain','odt']
  link-labels: true
  numbering: "1.1"
---

\pagebreak 

# Frontmatter

[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.592253.svg)](https://doi.org/10.5281/zenodo.592253)   ![GitHub Release](https://img.shields.io/github/v/release/iandol/opticka)   [![GitHub Commits Since](https://img.shields.io/github/commits-since/iandol/opticka/latest)](https://github.com/iandol/opticka/commits/main)  ![GitHub last commit](https://img.shields.io/github/last-commit/iandol/opticka)
 [![DeepWiki Docs](https://img.shields.io/badge/DeepWiki%20Docs-007ACC?logo=docsify&logoColor=ffffff)](https://deepwiki.com/iandol/opticka)    [![Open in Visual Studio Code](https://img.shields.io/badge/Open%20in%20Visual%20Studio%20Code-007ACC?logo=visual%20studio%20code&logoColor=ffffff)](https://vscode.dev/github/iandol/opticka)    [![Maintenance](https://img.shields.io/badge/Maintained%3F-yes-green.svg)](https://gitHub.com/iandol/opticka/graphs/commit-activity)    [![GPLv3 license](https://img.shields.io/badge/License-GPLv3-blue.svg)](http://perso.crans.org/besson/LICENSE.html)

Opticka is an object-oriented framework with optional GUI for the [Psychophysics toolbox (PTB)](http://psychtoolbox.org/), allowing full experimental presentation of complex visual or other stimuli with just a few lines of code. It is designed to work on Linux, macOS or Windows. It interfaces via strobed words and/or ethernet for recording neurophysiological and behavioural data. Rich behavioural task control is available by use of a [Finite State-Machine](http://iandol.github.io/OptickaDocs/classstate_machine.html#details) controller, in addition to simple method of constants (MOC) experiments.


# Getting Started



To install opticka, please see the appendix below.

> [!INFO]
> Opticka is flexible, you can use the classes as a foundation for your experiments piece-by-piece. One exception is `screenManager` which provides a unified wrapper around `Screen` and enables stimuli, eyetrakers and other devices to understand the degrees > pixels mappings and luminance calibrations etc. 

\pagebreak

# Opticka's Task Modes

``` {.include shift-heading-level-by=1}
uihelptask.md
```

\pagebreak 

# Opticka's State Machine

``` {.include shift-heading-level-by=1}
uihelpstate.md
```

\pagebreak 

# Opticka's User Functions

``` {.include shift-heading-level-by=1}
uihelpfunctions.md
```

\pagebreak 

# Opticka's Visual Stimuli

``` {.include shift-heading-level-by=1}
uihelpstims.md
```

\pagebreak 

# Opticka's Independant Variable Manager

``` {.include shift-heading-level-by=1}
uihelpvars.md
```

\pagebreak 

# Appendix

``` {.include shift-heading-level-by=1}
INSTALL.md
METHODS.md
```
