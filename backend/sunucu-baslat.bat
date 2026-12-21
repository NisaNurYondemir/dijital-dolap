@echo off
title Dijital Dolap backend (8000)
cd /d "%~dp0"
rem Bilgisayara ozel ayarlar (istege bagli, git disinda): sunucu-ayar.bat
rem Ornek: set DOLAP_PYTHON=D:\miniforge3\envs\dolap\python.exe
if exist sunucu-ayar.bat call sunucu-ayar.bat
if not defined DOLAP_PYTHON if exist venv\Scripts\python.exe set DOLAP_PYTHON=venv\Scripts\python.exe
if not defined DOLAP_PYTHON set DOLAP_PYTHON=python
rem Veritabani semasini guncelle (yeni tablolar/sutunlar varsa uygular)
"%DOLAP_PYTHON%" -m alembic upgrade head
"%DOLAP_PYTHON%" -m uvicorn main:app --host 0.0.0.0 --port 8000
