graph layers {
    layer client { address | connection | errors | login | wire; }
}

graph import {
    errors ++> address { Refused }
    errors ++> wire { Lost }
    errors ++> login { Refused }
    errors ++> connection { Lost, Refused, SqlError }
    address ++> connection { Address }
    login ++> connection { MECHANISM, PLUS, Scram, end_point_hash }
    wire ++> connection {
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
}
