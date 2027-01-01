# Зашифрованный DNS: DoT и DoH

Релиз `25.12.7-pejir01.126` (патч 0279). В образе появился резолвер
`smartdns`, и DNS-запросы роутера идут к нему по шифрованным каналам.

## Что настроено

| Что | Значение |
|---|---|
| Основной резолвер | Cloudflare, DNS-over-TLS: `1.1.1.1:853`, SNI `cloudflare-dns.com` |
| Основной резолвер | Cloudflare, DNS-over-HTTPS: `https://1.1.1.1/dns-query`, Host `cloudflare-dns.com` |
| Резерв | Яндекс, DoT `77.88.8.8:853` и DoH `https://77.88.8.8/dns-query`, имя `common.dot.dns.yandex.net` (`fallback`) |
| Слушает | `smartdns` - `127.0.0.1:6053` |
| dnsmasq | перенаправлен на `127.0.0.1#6053`, `noresolv=1` |
| Управление | LuCI: **Службы -> SmartDNS** |

Серверы заданы по IP-адресам, а имена нужны только для SNI и проверки
сертификата (`tls_host_verify`), поэтому резолвить их имена не требуется.

## Почему открытые DNS-серверы убраны

`smartdns` берёт список апстрим-серверов из resolv-файла `dnsmasq`
(`dhcp.@dnsmasq[0].resolvfile`). Открытые серверы оператора отвечают
быстрее зашифрованных, и `smartdns` выбрал бы их - тогда DoT/DoH не
использовались бы вовсе. Поэтому `dnsmasq` смотрит в отдельный пустой файл
`/etc/pejir-dns/resolv.conf`, а исходные значения (`server`, `noresolv`,
`resolvfile`) сохранены в `/etc/pejir-dns/` - их возвращает сторож, если
`smartdns` не поднялся.

## Сторож

`50-pejir-dns-watch` раз в 30 секунд:

* если `smartdns` включён, но не запущен - поднимает его;
* если подняться не удалось (нет сети, порт занят) или пользователь
  выключил `smartdns` в LuCI - возвращает `dnsmasq` обычные серверы, которые
  выдал WAN;
* если `smartdns` работает, но `dnsmasq` смотрит не в него - чинит и
  перезапускает `dnsmasq`.

То есть DNS роутера не зависит от одного процесса.

## Проверка на устройстве

```sh
# процесс жив?
pidof smartdns

# dnsmasq смотрит в smartdns?
uci get dhcp.@dnsmasq[0].server
uci get dhcp.@dnsmasq[0].noresolv

# ответ идёт по зашифрованному каналу?
logread | grep -i smartdns | tail -20
nslookup example.com 127.0.0.1
```

В журнале `smartdns` при старте пишет, какие серверы он использует
(`server`, `server-tls`, `server-https`). Ошибки TLS (`certificate verify
failed`) означают, что сервер недоступен из вашей сети - тогда помогает
резерв (Яндекс).

## Как отключить

В LuCI: **Службы -> SmartDNS** -> выключить и сохранить. Сторож увидит,
что `smartdns` выключен, и вернёт `dnsmasq` обычные серверы (в течение
30 секунд).

Ручная проверка после отключения:

```sh
uci get dhcp.@dnsmasq[0].server   # должно быть пусто
uci get dhcp.@dnsmasq[0].resolvfile   # /tmp/resolv.conf.d/resolv.conf.auto
```
