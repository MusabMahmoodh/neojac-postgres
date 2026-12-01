graph layers {
    layer client { client.*; }
}

graph import {
    client.errors ++> client.address { Refused }
    client.errors ++> client.wire { Lost }
    client.errors ++> client.login { Refused }
    client.errors ++> client.connection { Lost, Refused, SqlError }
    client.address ++> client.connection { Address }
    client.login ++> client.connection { MECHANISM, Scram }
    client.wire ++> client.connection {
        Incoming,
        Statement,
        cstring,
        encode,
        fields,
        message,
        row,
        ssl_request,
        startup,
        status,
    }
}
