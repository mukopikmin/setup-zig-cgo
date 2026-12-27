package main

import (
	"database/sql"
	"fmt"
	"log"
	"os"

	_ "github.com/mattn/go-sqlite3"
)

func main() {
	if len(os.Args) != 2 {
		log.Fatal("usage: sqlite DATABASE")
	}
	db, err := sql.Open("sqlite3", os.Args[1])
	if err != nil {
		log.Fatal(err)
	}
	defer db.Close()

	if _, err := db.Exec("CREATE TABLE messages (value TEXT NOT NULL)"); err != nil {
		log.Fatal(err)
	}
	if _, err := db.Exec("INSERT INTO messages (value) VALUES (?)", "SQLite works"); err != nil {
		log.Fatal(err)
	}
	var value string
	if err := db.QueryRow("SELECT value FROM messages").Scan(&value); err != nil {
		log.Fatal(err)
	}
	fmt.Println(value)
}
