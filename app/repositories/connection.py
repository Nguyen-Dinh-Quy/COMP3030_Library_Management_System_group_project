import os

import mysql.connector


def connect(user, password, *, autocommit=True):
    socket = os.environ.get("LIBRARY_DB_SOCKET")
    address = (
        {"unix_socket": socket} if socket else
        {"host": os.environ.get("LIBRARY_DB_HOST", "127.0.0.1"),
         "port": int(os.environ.get("LIBRARY_DB_PORT", "3306"))}
    )
    return mysql.connector.connect(
        **address, user=user, password=password,
        database=os.environ.get("LIBRARY_DB_NAME", "library_db"),
        autocommit=autocommit, connection_timeout=5,
    )
