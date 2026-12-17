FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /code

# 1) On copie d'abord les dépendances et on les installe
COPY app/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# 2) Puis seulement le code
COPY app ./app

# 3) On n'exécute pas l'API en administrateur
RUN useradd --create-home appuser
USER appuser

EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]