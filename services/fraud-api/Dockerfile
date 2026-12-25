FROM python:3.12-slim
WORKDIR /app
COPY services/fraud-api/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY services/fraud-api/app.py .
# The model is baked into the image: one image tag = one model version (easy rollback)
COPY model/ /app/model/
USER 10001
EXPOSE 8000
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log"]
