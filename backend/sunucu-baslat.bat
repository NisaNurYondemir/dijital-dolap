@echo off
title Dijital Dolap backend (8000)
set HF_HOME=D:\caches\hf
set TEMP=D:\tmp-build
set TMP=D:\tmp-build
cd /d D:\dijital_dolap_hepsi\dijital-dolap\backend
rem Veritabani semasini guncelle (yeni tablolar/sutunlar varsa uygular)
D:\miniforge3\envs\dolap\python.exe -m alembic upgrade head
D:\miniforge3\envs\dolap\python.exe -m uvicorn main:app --host 0.0.0.0 --port 8000
