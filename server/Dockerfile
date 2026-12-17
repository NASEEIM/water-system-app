# يُبنى من جذر المستودع: docker build -f server/Dockerfile .
FROM dart:3.5.4 AS build
WORKDIR /app
COPY packages/dawadiya_core packages/dawadiya_core
COPY server/pubspec.yaml server/
RUN cd server && dart pub get
COPY server server
RUN cd server && dart pub get --offline && dart compile exe bin/server.dart -o /app/server.exe

FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /app/server.exe /app/server
# نسخة من إعدادات السيرفر عشان تنسحب مع الصورة (docker cp) بدل اللصق اليدوي
COPY deploy/docker-compose.yml /deploy/docker-compose.yml
# نسخة الكمبيوتر (تنبني في GitHub قبل الصورة)
COPY build/web /app/web
EXPOSE 8080
CMD ["/app/server"]
