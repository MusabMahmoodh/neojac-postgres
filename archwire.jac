graph layers {
    layer client { client.*; }
    layer store { store; }
}

graph import {
    edge Client: client --> store;

    client.errors ++> client.address { Refused }
    client.errors ++> client.wire { Lost }
    client.errors ++> client.login { Refused }
    client.errors ++> client.connection { Lost, Refused, SqlError }
    client.address ++> client.connection { Address }
    client.login ++> client.connection { MECHANISM, PLUS, Scram, end_point_hash }
    client.wire ++> client.connection {
        Incoming,
        Statement,
        cstring,
        encode,
        fields,
        message,
        readable,
        row,
        ssl_request,
        startup,
        status,
    }
    client.errors ++> store { Lost, Refused, SqlError }
    client.address ++> store { Address, parse_address }
    client.connection ++> store { Connection, Result }
    client.wire ++> store { Param, Statement, bigint, bigints, text, texts }
}
